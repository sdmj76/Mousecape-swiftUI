// Exercise the real session monitor without changing preferences or WindowServer.
#import "MCDefs.h"
#import "MCPrefs.h"
#import "MousecapeHelper-Bridging-Header.h"
#import "create.h"
#import "scale.h"
#import <SystemConfiguration/SystemConfiguration.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

NSString *MCPreferencesCursorScaleKey = @"MCCursorScale";
NSString *MCPreferencesAppliedCursorKey = @"MCAppliedCursor";
NSString *MCPreferencesLastStartupSessionKey = @"session";
static id saved;
static float current;
static int writes, reads, failWrite, reapplications, syncs, preferenceReads;
static BOOL ignoreWrite, failRead, hasCape, hidden;
static CGSConnectionID connection = 1;
static SCDynamicStoreCallBack consoleCallback;
static CGDisplayReconfigurationCallBack displayCallback;
static NSString *consoleUser;

BOOL MCLoggerShouldLog(void) { return NO; }
void MCLoggerWrite(const char *format, ...) {}
void MCLoggerStart(void) { abort(); }
void MCLoggerClose(void) { abort(); }
Boolean CFPreferencesSynchronize(CFStringRef domain, CFStringRef user, CFStringRef host) {
    if (!CFEqual(domain, (__bridge CFStringRef)kMCDomain) ||
        !CFEqual(user, kCFPreferencesCurrentUser) || !CFEqual(host, kCFPreferencesAnyHost)) abort();
    syncs++;
    return true;
}
id MCDefault(NSString *key) {
    if ([key isEqual:MCPreferencesCursorScaleKey]) {
        if (++preferenceReads != syncs) abort();
        return saved;
    }
    if (hasCape && [key isEqual:MCPreferencesAppliedCursorKey]) return @"test";
    return nil;
}
void MCSetDefaultFor(id value, NSString *key, NSString *user, NSString *host) { abort(); }
NSString *MCIPCachedRegistrationStatus(void) { return @"verified"; }
NSString *MCIPCRegistrationStatus(BOOL recheck) { abort(); }
void MCIPCPrepareForLongAnimations(void) { abort(); }
BOOL MCCapeContainsLongAnimationAtPath(NSString *path) { abort(); }
NSString *backupStringForIdentifier(NSString *name) { abort(); }
BOOL backupAllCursors(void) { abort(); }
BOOL MCBackupExists(NSString *name) { abort(); }
BOOL applyCapeAtPath(NSString *path) { abort(); }
BOOL applyCapeAtPathReapply(NSString *path) { reapplications++; return YES; }
BOOL applyCapeReapply(NSDictionary *cape) { abort(); }
BOOL MCApplyCapeReportingReset(NSDictionary *cape, bool *didReset) { abort(); }

// Capture the installed callbacks. The run-loop source never fires on its own.
SCDynamicStoreRef SCDynamicStoreCreate(CFAllocatorRef allocator, CFStringRef name,
                                      SCDynamicStoreCallBack callback, SCDynamicStoreContext *context) {
    consoleCallback = callback;
    return (SCDynamicStoreRef)CFRetain(CFSTR("test-store"));
}
Boolean SCDynamicStoreSetNotificationKeys(SCDynamicStoreRef store, CFArrayRef keys, CFArrayRef patterns) {
    return true;
}
CFRunLoopSourceRef SCDynamicStoreCreateRunLoopSource(CFAllocatorRef allocator, SCDynamicStoreRef store, CFIndex order) {
    CFRunLoopSourceContext context = {0};
    return CFRunLoopSourceCreate(allocator, order, &context);
}
CFStringRef SCDynamicStoreCopyConsoleUser(SCDynamicStoreRef store, uid_t *uid, gid_t *gid) {
    return CFBridgingRetain(consoleUser);
}
CFDictionaryRef CGSessionCopyCurrentDictionary(void) { return NULL; }
CGError CGDisplayRegisterReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *info) {
    displayCallback = callback;
    return kCGErrorSuccess;
}
static void switchConsole(NSString *user) {
    consoleUser = user;
    consoleCallback((SCDynamicStoreRef)CFSTR("test-store"), (__bridge CFArrayRef)@[], NULL);
}

CGSConnectionID CGSMainConnectionID(void) { return connection; }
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
CGError CGSHideCursor(CGSConnectionID cid) {
    if (hidden) abort();
    hidden = YES;
    return kCGErrorSuccess;
}
CGError CGSShowCursor(CGSConnectionID cid) {
    if (!hidden) abort();
    hidden = NO;
    return kCGErrorSuccess;
}

static int failures;
#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "line %d: %s (current %.9g, writes %d, reads %d)\n", \
                __LINE__, #condition, current, writes, reads); \
        failures++; \
    } \
} while (0)

static void testMonitor(void) {
    saved = @1.25;
    CHECK(strcmp(startSessionMonitor(), "ready") == 0);
    CHECK(current == 1.25f && writes == 1 && reads == 1);
    switchConsole(nil);
    switchConsole(@"(null)");
    switchConsole(@"loginwindow");
    switchConsole([NSUserName() stringByAppendingString:@"-other"]);
    CHECK(writes == 1 && reads == 1);
    switchConsole(NSUserName());
    CHECK(writes == 2 && reads == 2);
    [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceDidWakeNotification object:nil];
    CHECK(writes == 3 && reads == 3);

    // A failed second write used to leave a temporary magnification active.
    writes = reads = 0;
    saved = @1.0;
    failWrite = 2;
    displayCallback(1, kCGDisplaySetModeFlag, NULL);
    CHECK(current == 1.0f && writes == 1 && reads == 1);

    writes = reads = failWrite = 0;
    hasCape = YES;
    saved = @1.5;
    displayCallback(1, kCGDisplayBeginConfigurationFlag | kCGDisplaySetModeFlag, NULL);
    CHECK(writes == 0 && reads == 0 && reapplications == 0);
    displayCallback(1, kCGDisplaySetModeFlag, NULL);
    CHECK(current == 1.5f && writes == 1 && reads == 1 && reapplications == 1);
}

static void testWorkerMonitor(void) {
    NSMutableArray *events = [NSMutableArray array];
    hasCape = YES;
    const char *status = startSessionMonitorWithReplay(^(NSString *trigger, NSString *user) {
        if ([trigger isEqual:@"console-user-change"]) {
            CHECK([user isEqual:NSUserName()]);
        } else {
            CHECK(user == nil);
        }
        [events addObject:trigger];
    });
    CHECK(strcmp(status, "ready") == 0 && events.count == 0);
    displayCallback(1, kCGDisplayBeginConfigurationFlag | kCGDisplayAddFlag, NULL);
    switchConsole(nil);
    switchConsole(@"loginwindow");
    switchConsole([NSUserName() stringByAppendingString:@"-other"]);
    CHECK(events.count == 0);
    displayCallback(1, kCGDisplayAddFlag, NULL);
    displayCallback(2, kCGDisplaySetModeFlag, NULL);
    [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceDidWakeNotification object:nil];
    switchConsole(NSUserName());
    CHECK(([events isEqual:@[@"display-change", @"display-change", @"system-wake", @"console-user-change"]]));
    CHECK(writes == 0 && reads == 0 && preferenceReads == 0 && reapplications == 0);

    // A different user can take the console between dispatch and worker exit.
    consoleUser = [NSUserName() stringByAppendingString:@"-other"];
    CHECK(MCWorkerRestoreCursorScale(@"display-change") == MCScaleRestoreStatusInactiveUser);
    CHECK(writes == 0 && reads == 0 && preferenceReads == 0);
    consoleUser = @"loginwindow";
    CHECK(MCWorkerRestoreCursorScale(@"helper-startup") == MCScaleRestoreStatusFailed);
    CHECK(writes == 0 && reads == 0 && preferenceReads == 0);
    consoleUser = NSUserName();
    saved = @2.25;
    CHECK(MCWorkerRestoreCursorScale(@"display-change") == MCScaleRestoreStatusRestored);
    CHECK(current == 2.25f && writes == 1 && reads == 1 && syncs == 1);
}

static void testScale(void) {
    saved = nil;
    CHECK(defaultCursorScale() == 1.0f);
    for (id invalid in @[@YES, @NO, @"2.5", @{}, @[], @0, @0.9, @16.0000001, @17, @(NAN), @(INFINITY)]) {
        saved = invalid;
        CHECK(defaultCursorScale() == 1.0f);
    }
    saved = @16;
    CHECK(defaultCursorScale() == 16.0f);
    saved = @1.75;
    CHECK(defaultCursorScale() == 1.75f);

    writes = reads = 0;
    connection = kCGSNullConnectionID;
    CHECK(isnan(cursorScale()) && !setCursorScale(2.0f));
    CHECK(writes == 0 && reads == 0);
    connection = 1;
    CHECK(!setCursorScale(NAN) && !setCursorScale(INFINITY) && !setCursorScale(0) && !setCursorScale(17));
    CHECK(writes == 0 && reads == 0);
    failWrite = 1;
    current = 1.5f;
    CHECK(!setCursorScale(2.0f) && writes == 1 && reads == 0 && current == 1.5f);
    failWrite = 0;
    ignoreWrite = YES;
    current = 1.50014f;
    CHECK(setCursorScale(1.5f));
    current = 1.50016f;
    CHECK(!setCursorScale(1.5f));
    current = 1.501f;
    CHECK(!setCursorScale(1.5f));
    current = 1.0f;
    CHECK(!setCursorScale(1.3f));
    ignoreWrite = NO;
    failRead = YES;
    CHECK(!setCursorScale(2.0f) && current == 2.0f);
    CHECK(isnan(cursorScale()));
    failRead = NO;
    current = NAN;
    CHECK(isnan(cursorScale()));
    current = 0;
    CHECK(isnan(cursorScale()));
    CHECK(setCursorScale(1.3f) && cursorScale() == 1.3f);
    CHECK(setCursorScale(16.0f) && current == 16.0f);
}

static void testDumpCleanup(void) {
    // Cancel before the first registry read. No real cursor images or file I/O.
    current = 2.0f;
    writes = 0;
    CHECK(!dumpCursorsToFile(@"/unused", ^BOOL(NSUInteger index, NSUInteger total) {
        CHECK(hidden && current == 1.0f);
        saved = @2.5;
        return NO;
    }));
    CHECK(!hidden && current == 2.0f && writes == 2 && [saved isEqual:@2.5]);
    failRead = YES;
    CHECK(!dumpCursorsToFile(@"/unused", ^BOOL(NSUInteger index, NSUInteger total) {
        CHECK(current == 2.0f);
        return NO;
    }));
    CHECK(!hidden && writes == 2);
    failRead = NO;
    @try {
        dumpCursorsToFile(@"/unused", ^BOOL(NSUInteger index, NSUInteger total) {
            @throw [NSException exceptionWithName:@"TestDump" reason:nil userInfo:nil];
        });
        CHECK(NO);
    } @catch (NSException *exception) {
        CHECK([exception.name isEqual:@"TestDump"]);
    }
    CHECK(!hidden && current == 2.0f && writes == 4);

    // Preserve a concurrent session scale write made while dump had set 1x.
    writes = 0;
    CHECK(!dumpCursorsToFile(@"/unused", ^BOOL(NSUInteger index, NSUInteger total) {
        CHECK(hidden && current == 1.0f);
        current = 3.0f;
        return NO;
    }));
    CHECK(!hidden && current == 3.0f && writes == 1);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        // Each monitor installs process-lifetime observers. Test them separately.
        if (argc == 2 && strcmp(argv[1], "--worker") == 0) {
            testWorkerMonitor();
        } else {
            testMonitor();
            testScale();
            testDumpCleanup();
        }
        if (failures) return 1;
        puts(argc == 2 ? "PASS: worker monitor dispatch without synchronous scale writes"
                       : "PASS: session scale, console ownership, preferences, readback and dump cleanup");
    }
    return 0;
}
