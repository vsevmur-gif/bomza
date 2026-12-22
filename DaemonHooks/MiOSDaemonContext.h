// MiOSDaemonContext.h
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <sys/types.h>
@interface MiOSDaemonContext : NSObject
@property (nonatomic, copy) NSString *owner;
@property (nonatomic, copy) NSString *containerID;
@property (nonatomic, copy) NSString *home;
@property (nonatomic, copy) NSString *birth;
@property (nonatomic, copy) NSDictionary *settings;
@property (nonatomic) pid_t pid;
@property (nonatomic) BOOL blocked;
@end
MiOSDaemonContext *MiOSContextForPID(pid_t pid);
MiOSDaemonContext *MiOSCurrentDaemonContext(void);
void MiOSWithDaemonContext(MiOSDaemonContext *context, void (^body)(void));
NSString *MiOSOwnerForPID(pid_t pid);
NSString *MiOSDaemonMapPath(MiOSDaemonContext *context, NSString *path, BOOL create);
void MiOSDaemonRecordOperation(NSString *operation, MiOSDaemonContext *context);
void MiOSDaemonCapability(NSString *name, BOOL installed);
BOOL MiOSDaemonMethodMatches(Method method, const char *result, NSArray<NSString *> *arguments);
void *MiOSDaemonSymbol(const char *name);
void MiOSInstallDaemonModule(void);
void MiOSRejectCurrentConnection(void);
BOOL MiOSDaemonClaimMethod(Method method);
BOOL MiOSDaemonObjectReplyBlock(id block);
void MiOSDaemonBlockSharedStore(void);
