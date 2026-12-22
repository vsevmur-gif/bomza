#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// Storage must remain alive for the lifetime of the process, including failures.
// An objc_direct function receives self, then its explicit arguments: NO _cmd.
typedef struct {
    __unsafe_unretained Class cls;
    SEL selector;
    IMP original;
    void *target;
    BOOL direct;
    BOOL attempted;
    BOOL installed;
} MiOSDaemonHook;

BOOL MiOSDaemonPrepareHook(Class cls, SEL selector, const char *result,
                          NSArray<NSString *> *arguments, const char *sourceEncoding,
                          MiOSDaemonHook *slot);
BOOL MiOSDaemonPrepareCategoryHook(Class cls, SEL selector, NSString *category, const char *result,
                                  NSArray<NSString *> *arguments, const char *sourceEncoding,
                                  MiOSDaemonHook *slot);
BOOL MiOSDaemonInstallHook(MiOSDaemonHook *slot, IMP messageReplacement, void *directReplacement);
BOOL MiOSDaemonHooksHealthy(void);
void MiOSDaemonHookCapacityExceeded(Class cls, SEL selector);
void MiOSDaemonHookDetail(NSString *key, NSDictionary *detail);

// Distinct static entry points avoid receiver-class lookup: super calls and
// unrelated classes with the same selector must use their own original.
#define MIOS_HOOK_SLOTS(M) \
    M(0) M(1) M(2) M(3) M(4) M(5) M(6) M(7) \
    M(8) M(9) M(10) M(11) M(12) M(13) M(14) M(15) \
    M(16) M(17) M(18) M(19) M(20) M(21) M(22) M(23) \
    M(24) M(25) M(26) M(27) M(28) M(29) M(30) M(31)
#define MIOS_HOOK_SLOT_COUNT 32

#ifdef MIOS_HOOK_TESTING
typedef struct {
    void *(*find)(NSString *, Class, SEL);
    void (*message)(Class, SEL, IMP, IMP *);
    void (*function)(void *, void *, void **);
    const char *(*classImage)(Class);
    NSString *(*symbolImage)(void *);
    void *(*findNamed)(NSString *, NSString *);
} MiOSDaemonTestHookBackend;
void MiOSDaemonSetTestHookBackend(MiOSDaemonTestHookBackend backend);
#endif
