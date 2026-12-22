#pragma once
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// This log is deliberately independent of Foundation and contains no request
// data. Only identifiers from this fixed set may appear in public logging.
static inline const char *MiOSBootModule(const char *process) {
    static const char *const services[] = {
        "securityd", "cfprefsd", "containermanagerd", "lsd",
        "accountsd", "mediaserverd", "SpringBoard"
    };
    for (unsigned i = 0; process && i < sizeof(services) / sizeof(*services); ++i)
        if (!strcmp(process, services[i])) return services[i];
    return "unknown";
}

static inline bool MiOSBootStageKnown(const char *stage) {
    static const char *const stages[] = {
        "constructor-enter", "startup-worker-enter", "springboard-deferred-enter",
        "profile-request-enter", "profile-granted", "profile-rejected", "module-dispatch",
        "xpc-hook-enter", "xpc-hook-return", "xpc-symbol-unavailable", "xpc-hook-unavailable",
        "module-install-enter", "module-install-return", "module-capability-ready",
        "module-capability-unavailable", "report-directory-failed", "report-write-failed",
        "report-write-ok", "image-registration-enter", "image-registration-return",
        "image-retry-enter", "image-retry-return", "timed-retry-enter",
        "timed-retry-return", "file-log-unavailable"
    };
    for (unsigned i = 0; stage && i < sizeof(stages) / sizeof(*stages); ++i)
        if (!strcmp(stage, stages[i])) return true;
    return false;
}

// These once-per-start checkpoints precede a synchronous request or the
// first installation attempt. No sync for ordinary reports or retries.
static inline bool MiOSBootFlushStage(const char *stage) {
    return !strcmp(stage, "profile-request-enter") || !strcmp(stage, "xpc-hook-enter") ||
           !strcmp(stage, "module-dispatch") || !strcmp(stage, "module-install-enter");
}

// A successful write and an unsuccessful flush are separate outcomes. Never
// replay a whole record merely because the platform refused a flush.
static inline bool MiOSAppendBootRecord(const char *directory, const char *process,
                                        const char *stage, long timestamp, bool *flushFailed) {
    if (!directory || !MiOSBootStageKnown(stage)) return false;
    char name[80], line[160];
    int n = snprintf(name, sizeof(name), "daemon-%u-%d.log", (unsigned)getuid(), getpid());
    if (n <= 0 || n >= (int)sizeof(name)) return false;
    int count = snprintf(line, sizeof(line), "%ld pid=%d stage=%s module=%s\n",
                         timestamp, getpid(), stage, MiOSBootModule(process));
    if (count <= 0 || count >= (int)sizeof(line)) return false;
    int parent = open(directory, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (parent < 0) return false;
    struct stat folder;
    if (fstat(parent, &folder) || !S_ISDIR(folder.st_mode) || (folder.st_mode & 0022)) {
        close(parent);
        return false;
    }
    int fd = openat(parent, name, O_WRONLY | O_APPEND | O_CREAT | O_NONBLOCK |
                    O_CLOEXEC | O_NOFOLLOW, 0600);
    close(parent);
    if (fd < 0) return false;
    struct stat info;
    bool ok = fstat(fd, &info) == 0 && S_ISREG(info.st_mode) && info.st_nlink == 1 &&
              info.st_uid == getuid() && (info.st_mode & 07777) == 0600 &&
              info.st_size >= 0 && info.st_size <= 65536 - count;
    if (ok) {
        ssize_t written = write(fd, line, (size_t)count);
        if (written < 0 && errno == EINTR) written = write(fd, line, (size_t)count);
        ok = written == count;
        if (ok && flushFailed && MiOSBootFlushStage(stage) && fsync(fd) != 0)
            *flushFailed = true;
    }
    close(fd);
    return ok;
}

static inline bool MiOSAppendBootLog(const char *directory, const char *process,
                                     const char *stage, long timestamp) {
    return MiOSAppendBootRecord(directory, process, stage, timestamp, NULL);
}

// Owned exclusively by the installation queue. With no grant, a denied
// open is attempted once. Preserve all four possible early stages in fixed
// memory. Retry only the unwritten suffix on grant, with original times.
typedef struct {
    struct { char stage[40]; long timestamp; } pending[4];
    unsigned count;
    unsigned directoryIndex;
    bool flushFailed;
} MiOSBootJournal;

// The fallback is the existing daemon-status grant. Pin a working path
// so a run is never silently split across two files. No directory creation,
// permissions change or extra sandbox grant is done by a service.
static inline bool MiOSBootWriteAvailable(MiOSBootJournal *journal, const char *directory,
                                           const char *fallback, const char *process,
                                           const char *stage, long timestamp) {
    if (journal->directoryIndex != 2 &&
        MiOSAppendBootRecord(directory, process, stage, timestamp, &journal->flushFailed)) {
        journal->directoryIndex = 1;
        return true;
    }
    if (journal->directoryIndex != 1 && fallback &&
        MiOSAppendBootRecord(fallback, process, stage, timestamp, &journal->flushFailed)) {
        journal->directoryIndex = 2;
        return true;
    }
    return false;
}

static inline bool MiOSBootRecord(MiOSBootJournal *journal, const char *directory,
                                  const char *fallback, const char *process,
                                  const char *stage, long timestamp) {
    if (!journal || !MiOSBootStageKnown(stage)) return false;
    bool early = !strcmp(stage, "constructor-enter") || !strcmp(stage, "startup-worker-enter") ||
                 !strcmp(stage, "springboard-deferred-enter") || !strcmp(stage, "profile-request-enter");
    if (early) {
        if (!journal->count &&
            MiOSBootWriteAvailable(journal, directory, fallback, process, stage, timestamp)) return true;
        if (journal->count < 4 && strlen(stage) < sizeof(journal->pending[0].stage)) {
            unsigned index = journal->count++;
            memcpy(journal->pending[index].stage, stage, strlen(stage) + 1);
            journal->pending[index].timestamp = timestamp;
        }
        return false;
    }
    bool complete = true;
    if (journal->count && !strcmp(stage, "profile-granted")) {
        for (unsigned i = 0; i < journal->count; ++i) {
            if (!MiOSBootWriteAvailable(journal, directory, fallback, process, journal->pending[i].stage,
                                        journal->pending[i].timestamp)) {
                complete = false;
                break;
            }
        }
        journal->count = 0;
    }
    if (journal->count && !strcmp(stage, "profile-rejected")) return false;
    return MiOSBootWriteAvailable(journal, directory, fallback, process, stage, timestamp) && complete;
}
