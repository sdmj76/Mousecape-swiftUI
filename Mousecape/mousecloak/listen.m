//
//  listen.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "listen.h"
#import "apply.h"
#import <SystemConfiguration/SystemConfiguration.h>
#import "MCPrefs.h"
#import "MCDefs.h"
#import "CGSCursor.h"
#import <Cocoa/Cocoa.h>
#import "scale.h"

NSString *appliedCapePathForUser(NSString *user) {
    // Validate user - must not be empty or contain path separators
    if (!user || user.length == 0 || [user containsString:@"/"] || [user containsString:@".."]) {
        MMLog(BOLD RED "Invalid username" RESET);
        return nil;
    }

    NSString *home = NSHomeDirectoryForUser(user);
    if (!home) {
        MMLog(BOLD RED "Could not get home directory for user" RESET);
        return nil;
    }

    NSString *ident = MCDefault(@"MCAppliedCursor");

    // Validate identifier - remove any path traversal attempts
    if (ident && ([ident containsString:@"/"] || [ident containsString:@".."])) {
        MMLog(BOLD RED "Invalid cape identifier" RESET);
        return nil;
    }

    if (!ident || ident.length == 0) {
        return nil;
    }

    NSString *appSupport = [home stringByAppendingPathComponent:@"Library/Application Support"];
    NSString *capePath = [[[appSupport stringByAppendingPathComponent:@"Mousecape/capes"] stringByAppendingPathComponent:ident] stringByAppendingPathExtension:@"cape"];

    // Ensure the final path is within the expected directory
    NSString *standardPath = [capePath stringByStandardizingPath];
    NSString *expectedPrefix = [[appSupport stringByAppendingPathComponent:@"Mousecape/capes"] stringByStandardizingPath];
    if (![standardPath hasPrefix:expectedPrefix]) {
        MMLog(BOLD RED "Path traversal detected" RESET);
        return nil;
    }

    return capePath;
}

static void reapplySavedCape(const char *trigger, NSString *user) {
    NSTimeInterval startedAt = NSProcessInfo.processInfo.systemUptime;
    MMLog("Session reapply | trigger=%s stage=resolve-cape status=begin", trigger);
    NSString *path = appliedCapePathForUser(user);
    if (!path) {
        MMLog("Session reapply | trigger=%s stage=resolve-cape status=skipped reason=no-cape-path", trigger);
        return;
    }
    MMLog("Session reapply | trigger=%s stage=apply-cape status=begin file=%s", trigger, path.lastPathComponent.UTF8String);
    BOOL success = applyCapeAtPathReapply(path);
    MMLog("Session reapply | trigger=%s stage=apply-cape status=%s elapsed_ms=%.1f",
          trigger, success ? "success" : "failed", (NSProcessInfo.processInfo.systemUptime - startedAt) * 1000);
}

static id observeSystemWake(void) {
    return [NSWorkspace.sharedWorkspace.notificationCenter
        addObserverForName:NSWorkspaceDidWakeNotification
        object:nil
        queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *notification) {
            reapplySavedCape("system-wake", NSUserName());
            float scale = defaultCursorScale();
            BOOL scaleRestored = setCursorScale(scale);
            MMLog("Wake recovery: cursor scale %.2fx update %s", scale, scaleRestored ? "succeeded" : "failed");
        }];
}

static void UserSpaceChanged(SCDynamicStoreRef	store, CFArrayRef changedKeys, void *info) {
    MMLog("========================================");
    MMLog("=== USER SPACE CHANGED EVENT ===");
    MMLog("========================================");

    CFStringRef currentConsoleUser = SCDynamicStoreCopyConsoleUser(store, NULL, NULL);

    MMLog("Console user: %s", currentConsoleUser ? [(__bridge NSString *)currentConsoleUser UTF8String] : "(null)");
    MMLog("Changed keys count: %ld", CFArrayGetCount(changedKeys));

    if (!currentConsoleUser || CFEqual(currentConsoleUser, CFSTR("loginwindow"))) {
        MMLog("Skipping - loginwindow or no user");
        if (currentConsoleUser) CFRelease(currentConsoleUser);
        return;
    }

    reapplySavedCape("console-user-change", (__bridge NSString *)currentConsoleUser);

    setCursorScale(defaultCursorScale());
    MMLog("Cursor scale applied");

    CFRelease(currentConsoleUser);
}

void reconfigurationCallback(CGDirectDisplayID display,
    	CGDisplayChangeSummaryFlags flags,
    	void *userInfo) {
    MMLog("========================================");
    MMLog("=== DISPLAY RECONFIGURATION EVENT ===");
    MMLog("========================================");
    MMLog("Display ID: %u", display);
    MMLog("Flags: 0x%x", flags);
    MMLog("  kCGDisplayBeginConfigurationFlag: %s", (flags & kCGDisplayBeginConfigurationFlag) ? "YES" : "NO");
    MMLog("  kCGDisplaySetMainFlag: %s", (flags & kCGDisplaySetMainFlag) ? "YES" : "NO");
    MMLog("  kCGDisplayAddFlag: %s", (flags & kCGDisplayAddFlag) ? "YES" : "NO");
    MMLog("  kCGDisplayRemoveFlag: %s", (flags & kCGDisplayRemoveFlag) ? "YES" : "NO");

    reapplySavedCape("display-change", NSUserName());

    // Re-apply the saved cursor scale from preferences.
    // On macOS 27 beta, display reconfiguration can reset the system cursor
    // scale to 1.0, so we must restore from the user's saved preference rather
    // than reading the (already-reset) current value from the system.
    float savedScale = defaultCursorScale();
    float currentScale = 0;
    CGSGetCursorScale(CGSMainConnectionID(), &currentScale);
    MMLog("Cursor scale after display change: %.2f (saved: %.2f)", currentScale, savedScale);
    // Force a re-apply even if values match — some macOS versions ignore
    // a "same-value" set and need a nudge to actually take effect.
    CGSSetCursorScale(CGSMainConnectionID(), savedScale + .3f);
    setCursorScale(savedScale);
    MMLog("Cursor scale restored to %.2f", savedScale);
}


void listener(void) {
    NSApplicationLoad();
    MCLoggerStart();
    MMLog("=== MOUSECAPE HELPER DAEMON STARTED ===");

    SCDynamicStoreRef store = SCDynamicStoreCreate(NULL, CFSTR("com.apple.dts.ConsoleUser"), UserSpaceChanged, NULL);
    assert(store != NULL);

    CFStringRef key = SCDynamicStoreKeyCreateConsoleUser(NULL);
    assert(key != NULL);

    CFArrayRef keys = CFArrayCreate(NULL, (const void **)&key, 1, &kCFTypeArrayCallBacks);
    assert(keys != NULL);

    Boolean success = SCDynamicStoreSetNotificationKeys(store, keys, NULL);
    assert(success);

    id wakeObserver = observeSystemWake();
    CGDisplayRegisterReconfigurationCallback(reconfigurationCallback, NULL);
    MMLog(BOLD CYAN "Listening for Display changes" RESET);

    CFRunLoopSourceRef rls = SCDynamicStoreCreateRunLoopSource(NULL, store, 0);
    assert(rls != NULL);
    MMLog(BOLD CYAN "Listening for User changes" RESET);

    // Check CGS Connection
    MMLog("--- Checking CGS Connection ---");
    CGSConnectionID cid = CGSMainConnectionID();
    MMLog("CGSMainConnectionID: %d", cid);

    // Apply the cape for the user on load (if configured)
    MMLog("--- Initial Cape Check ---");
    NSString *initialCapePath = appliedCapePathForUser(NSUserName());
    MMLog("Cape path: %s", initialCapePath ? initialCapePath.UTF8String : "(none)");
    if (initialCapePath) {
        MMLog("--- Applying initial cape ---");
        BOOL applySuccess = applyCapeAtPath(initialCapePath);
        MMLog("Initial apply result: %s", applySuccess ? "SUCCESS" : "FAILED");
    } else {
        MMLog("No cape configured - running in standby mode");
    }
    setCursorScale(defaultCursorScale());
    MMLog("Initial cursor scale applied");

    CFRunLoopAddSource(CFRunLoopGetCurrent(), rls, kCFRunLoopDefaultMode);
    MMLog("Entering run loop...");
    CFRunLoopRun();

    // Cleanup
    MMLog("Exiting run loop, cleaning up...");
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:wakeObserver];
    CFRunLoopSourceInvalidate(rls);
    CFRelease(rls);
    CFRelease(keys);
    CFRelease(key);
    CFRelease(store);

    MCLoggerClose();
}

const char *startSessionMonitor(void) {
    MMLog("Session monitor | stage=connect-dynamic-store status=begin");
    SCDynamicStoreRef store = SCDynamicStoreCreate(NULL, CFSTR("com.apple.dts.ConsoleUser"), UserSpaceChanged, NULL);
    if (!store) {
        MMLog("Session monitor | stage=connect-dynamic-store status=failed SCError=%d", SCError());
        return "dynamic-store-unavailable";
    }

    MMLog("Session monitor | stage=subscribe-console-user status=begin");
    NSString *key = CFBridgingRelease(SCDynamicStoreKeyCreateConsoleUser(NULL));
    if (!key || !SCDynamicStoreSetNotificationKeys(store, (__bridge CFArrayRef)@[key], NULL)) {
        MMLog("Session monitor | stage=subscribe-console-user status=failed SCError=%d", SCError());
        CFRelease(store);
        return "console-user-subscription-failed";
    }

    MMLog("Session monitor | stage=create-run-loop-source status=begin");
    CFRunLoopSourceRef rls = SCDynamicStoreCreateRunLoopSource(NULL, store, 0);
    if (!rls) {
        MMLog("Session monitor | stage=create-run-loop-source status=failed SCError=%d", SCError());
        CFRelease(store);
        return "run-loop-source-unavailable";
    }

    // The notification center retains this observer for the Helper's lifetime.
    observeSystemWake();
    MMLog("Session monitor | stage=subscribe-system-wake status=ready");
    CGError displayStatus = CGDisplayRegisterReconfigurationCallback(reconfigurationCallback, NULL);
    MMLog("Session monitor | stage=subscribe-display-change status=%s CGError=%d",
          displayStatus == kCGErrorSuccess ? "ready" : "failed", displayStatus);

    reapplySavedCape("helper-startup", NSUserName());
    BOOL scaleRestored = setCursorScale(defaultCursorScale());
    MMLog("Session monitor | stage=restore-scale status=%s", scaleRestored ? "success" : "failed");

    CFRunLoopAddSource(CFRunLoopGetMain(), rls, kCFRunLoopDefaultMode);
    MMLog("Session monitor | stage=attach-run-loop-source status=ready");

    // Intentionally not releasing store/rls — they must stay alive
    // for the lifetime of the app to keep the session monitor active.
    return displayStatus == kCGErrorSuccess ? "ready" : "display-subscription-failed";
}
