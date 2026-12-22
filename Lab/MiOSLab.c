#include "MiOSLab.h"
#include "LabSelectionFilter.h"
#include <fcntl.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

#define LAB_LIMIT (1024U * 1024U)
static const char *client(const char *id) {
    if (!id) return NULL;
    if (!strcmp(id, LAB_HOST)) return "app";
    if (LAB_WIDGET_ENABLED && !strcmp(id, LAB_WIDGET)) return "widget";
    return NULL;
}
static bool privateNode(int fd, bool directory) {
    struct stat s;
    return fd >= 0 && !fstat(fd, &s) && s.st_uid == geteuid() && !(s.st_mode & 0077) &&
        (directory ? S_ISDIR(s.st_mode) : (S_ISREG(s.st_mode) && s.st_nlink == 1));
}
#ifdef LAB_GROUP
static bool hostAlive(int root) {
    int fd=openat(root,".host",O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) return false;
    bool alive=privateNode(fd,false) && flock(fd,LOCK_SH|LOCK_NB)<0 && errno==EWOULDBLOCK;
    close(fd);
    return alive;
}
#endif
static int acquire(int root, const char *id) {
    if (!client(id) || !privateNode(root, true)) return -1;
    int fd = openat(root, ".lock", O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK, 0600);
    if (!privateNode(fd,false) || flock(fd,LOCK_EX|LOCK_NB)) {
        if (fd >= 0) close(fd);
        return -1;
    }
#ifdef LAB_GROUP
    if (strcmp(id,LAB_HOST) && !hostAlive(root)) { close(fd); return -1; }
#endif
    return fd;
}
#ifdef LAB_GROUP
int LabBeginHost(int root,const char *id) {
    if (!id || strcmp(id,LAB_HOST)) return -1;
    int lock=acquire(root,id);
    if (lock<0) return -1;
    int lease=openat(root,".host",O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK,0600);
    // Invalidate yesterday's selection before the extension can acquire .lock.
    if (!privateNode(lease,false) || flock(lease,LOCK_EX|LOCK_NB) ||
        (unlinkat(root,".selected",0) && errno!=ENOENT)) {
        if (lease>=0) close(lease);
        lease=-1;
    }
    close(lock);
    return lease;
}
#endif
static int subdir(int root, const char *name, bool create) {
    if (create) (void)mkdirat(root,name,0700);
    int fd = openat(root,name,O_DIRECTORY|O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (privateNode(fd,true)) return fd;
    if (fd >= 0) close(fd);
    return -1;
}
static bool replace(int dir, const char *name, const void *data, size_t size) {
    // All writers hold the same lock. Discard only an interrupted temporary file.
    (void)unlinkat(dir,".pending",0);
    int fd=openat(dir,".pending",O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if (fd<0) return false;
    bool ok=write(fd,data,size)==(ssize_t)size && fsync(fd)==0;
    if (close(fd)) ok=false;
    if (ok && renameat(dir,".pending",dir,name)==0) return true;
    (void)unlinkat(dir,".pending",0);
    return false;
}
static ssize_t load(int dir,const char *name,void *buf,size_t cap) {
    int fd=openat(dir,name,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) return -1;
    struct stat st;
    ssize_t result=-1;
    if (privateNode(fd,false) && !fstat(fd,&st) && st.st_size>=0 &&
        (size_t)st.st_size<=cap && st.st_size<=LAB_LIMIT &&
        read(fd,buf,(size_t)st.st_size)==st.st_size) result=(ssize_t)st.st_size;
    close(fd);
    return result;
}
static bool current(int root, LabSelection *out) {
    if (load(root,".selected",out,sizeof(*out))!=sizeof(*out)) return false;
    if (out->bytes[0]!='A' && out->bytes[0]!='B') return false;
    for (size_t i=1;i<sizeof(*out);i++) if (out->bytes[i]) return true;
    return false;
}
bool LabClearSelection(int root,const char *id,LabSelection *out) {
    if (!out) return false;
    memset(out,0,sizeof(*out));
    if (!id || strcmp(id,LAB_HOST)) return false;
    int lock=acquire(root,id);
    if (lock<0) return false;
    bool cleared=unlinkat(root,".selected",0)==0 || errno==ENOENT;
    close(lock);
    return cleared;
}
bool LabSelect(int root,const char *id,char profile,bool confirmed,LabSelection *out) {
    if (!out) return false;
    memset(out,0,sizeof(*out));
    if (!id || strcmp(id,LAB_HOST) || !confirmed || (profile!='A' && profile!='B')) return false;
    int lock=acquire(root,id);
    if (lock<0) return false;
    LabSelection next={{0}};
    next.bytes[0]=(unsigned char)profile;
    int random=open("/dev/urandom",O_RDONLY|O_CLOEXEC);
    bool ok=random>=0 && read(random,next.bytes+1,16)==16;
    if (random>=0) close(random);
    if (ok && replace(root,".selected",&next,sizeof(next))) *out=next;
    close(lock);
    return out->bytes[0]!=0;
}
bool LabAttach(int root,const char *id,char expected,LabSelection *out) {
    if (!out) return false;
    memset(out,0,sizeof(*out));
    int lock=acquire(root,id);
    if (lock<0) return false;
    LabSelection next;
    bool ok=current(root,&next) && next.bytes[0]==expected;
    if (ok) *out=next;
    close(lock);
    return ok;
}
static ssize_t accessItem(int root,const char *id,const LabSelection *snapshot,enum LabArea area,
                         const char *key,void *output,const void *input,size_t size) {
    if (!snapshot || !key || !key[0] || strlen(key)>64 ||
        strspn(key,"abcdefghijklmnopqrstuvwxyz0123456789_-")!=strlen(key) ||
        (area!=LabFiles && area!=LabSettings) || (!input && !output) || size>LAB_LIMIT) return -1;
    int lock=acquire(root,id);
    if (lock<0) return -1;
    ssize_t result=-1;
    LabSelection live;
    if (current(root,&live) && !memcmp(snapshot,&live,sizeof(live))) {
        const char *parts[]={live.bytes[0]=='A'?"A":"B",client(id),area==LabFiles?"files":"settings"};
        int dir=root;
        for (size_t i=0;i<3;i++) {
            int next=subdir(dir,parts[i],input!=NULL);
            if (dir!=root) close(dir);
            dir=next;
            if (dir<0) break;
        }
        if (dir>=0) {
            if (input) result=replace(dir,key,input,size)?(ssize_t)size:-1;
            else result=load(dir,key,output,size);
            close(dir);
        }
    }
    close(lock);
    return result;
}
bool LabWrite(int root,const char *id,const LabSelection *session,enum LabArea area,
              const char *key,const void *data,size_t length) {
    return data && accessItem(root,id,session,area,key,NULL,data,length)>=0;
}
ssize_t LabRead(int root,const char *id,const LabSelection *session,enum LabArea area,
                const char *key,void *data,size_t capacity) {
    if (!data || capacity>LAB_LIMIT) return -1;
    ssize_t n=accessItem(root,id,session,area,key,data,NULL,capacity);
    if (n<0) memset(data,0,capacity);
    return n;
}
