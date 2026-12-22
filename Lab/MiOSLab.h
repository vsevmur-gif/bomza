#pragma once
#include <stddef.h>
#include <stdbool.h>
#include <sys/types.h>

// For an explicitly linked sample application and its own test extension only.
// root must point to a dedicated private directory owned by this application.
typedef struct { unsigned char bytes[17]; } LabSelection;
enum LabArea { LabFiles, LabSettings };
// Call on each new host launch and when closing the selected profile.
// Removes the active selection only. Both profiles' data remain on disk.
bool LabClearSelection(int root, const char *bundle, LabSelection *out);
bool LabSelect(int root, const char *bundle, char profile, bool confirmed, LabSelection *out);
bool LabAttach(int root, const char *bundle, char expected, LabSelection *out);
bool LabWrite(int root, const char *bundle, const LabSelection *selection, enum LabArea area,
              const char *key, const void *data, size_t length);
ssize_t LabRead(int root, const char *bundle, const LabSelection *selection, enum LabArea area,
                const char *key, void *data, size_t capacity);

// Device App Group build only. Keep this descriptor open throughout the host session.
int LabBeginHost(int root, const char *bundle);
