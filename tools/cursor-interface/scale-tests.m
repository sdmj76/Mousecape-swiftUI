// Exercise the real display callback without changing preferences or WindowServer.
#import "MCDefs.h"
#import "MCPrefs.h"
#import "AdaptiveCursorIPC/AdaptiveCursorIPC.h"
#import "apply.h"
#import "backup.h"
#import "scale.h"

extern void reconfigurationCallback(CGDirectDisplayID, CGDisplayChangeSummaryFlags, void *);

NSString *MCPreferencesCursorScaleKey = @"scale";
NSString *MCPreferencesLastStartupSessionKey = @"session";
static float saved, current;
static int writes, reads, failWrite, reapplications;
static BOOL ignoreWrite, failRead, hasCape;

BOOL MCLoggerShouldLog(void) { return NO; }
void MCLoggerWrite(const char *format, ...) {}
id MCDefault(NSString *key) {
    if ([key isEqual:MCPreferencesCursorScaleKey]) return @(saved);
    if (hasCape && [key isEqual:@"MCAppliedCursor"]) return @"test";
    return nil;
}
void MCSetDefaultFor(id value, NSString *key, NSString *user, NSString *host) { abort(); }
NSString *MCIPCachedRegistrationStatus(void) { return @"verified"; }
NSString *MCIPCRegistrationStatus(BOOL recheck) { abort(); }
void MCIPCPrepareForLongAnimations(void) { abort(); }
BOOL MCCapeContainsLongAnimationAtPath(NSString *path) { abort(); }
NSString *backupStringForIdentifier(NSString *name) { abort(); }
BOOL MCBackupExists(NSString *name) { abort(); }
BOOL applyCapeAtPath(NSString *path) { abort(); }
BOOL applyCapeAtPathReapply(NSString *path) { reapplications++; return YES; }

CGSConnectionID CGSMainConnectionID(void) { return 1; }
CGError CGSGetCursorScale(CGSConnectionID cid, float *value) {
    reads++;
    if (failRead) return kCGErrorFailure;
    *value = current;
    return kCGErrorSuccess;
}
CGError CGSSetCursorScale(CGSConnectionID cid, float value) {
    if (++writes == failWrite) return kCGErrorFailure;
    if (!ignoreWrite) current = value;
    return kCGErrorSuccess;
}

#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "line %d: %s (saved %.2f, current %.2f, writes %d, reads %d)\n", \
                __LINE__, #condition, saved, current, writes, reads); \
        failures++; \
    } \
} while (0)

int main(void) {
    @autoreleasepool {
        int failures = 0;
        // A failed second write used to leave the temporary +0.3 scale active.
        saved = current = 1.0f;
        failWrite = 2;
        reconfigurationCallback(1, kCGDisplaySetModeFlag, NULL);
        CHECK(current == saved && writes == 1 && reads == 1);

        writes = reads = failWrite = 0;
        hasCape = YES;
        saved = 1.5f;
        current = 1.0f;
        reconfigurationCallback(1, kCGDisplayBeginConfigurationFlag | kCGDisplaySetModeFlag, NULL);
        CHECK(writes == 0 && reads == 0 && reapplications == 0);
        reconfigurationCallback(1, kCGDisplaySetModeFlag, NULL);
        CHECK(current == saved && writes == 1 && reads == 1 && reapplications == 1);

        writes = reads = 0;
        failWrite = 1;
        CHECK(!setCursorScale(2.0f) && writes == 1 && reads == 0 && current == saved);
        failWrite = 0;
        ignoreWrite = YES;
        CHECK(!setCursorScale(2.0f) && current == saved);
        ignoreWrite = NO;
        failRead = YES;
        CHECK(!setCursorScale(2.0f));
        CHECK(isnan(cursorScale()));
        failRead = NO;
        CHECK(setCursorScale(1.3f) && current == 1.3f);
        CHECK(cursorScale() == 1.3f);
        saved = NAN;
        CHECK(defaultCursorScale() == 1.0f);
        writes = 0;
        CHECK(!setCursorScale(NAN) && !setCursorScale(0) && !setCursorScale(17) && writes == 0);
        CHECK(setCursorScale(16.0f) && current == 16.0f);
        if (failures) return 1;
        puts("cursor scale tests passed");
    }
    return 0;
}
