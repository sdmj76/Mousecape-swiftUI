//
//  listen.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "listen.h"
#import "apply.h"
#import "backup.h"
#import "AdaptiveCursorIPC/AdaptiveCursorIPC.h"
#import <SystemConfiguration/SystemConfiguration.h>
#import <CoreGraphics/CGSession.h>
#import "MCPrefs.h"
#import "MCDefs.h"
#import "CGSCursor.h"
#import <Cocoa/Cocoa.h>
#import <dispatch/dispatch.h>
#include <string.h>
#import "scale.h"

// Installed once, before registering callbacks. Only the login item supplies
// this handler. The CLI's listener continues to apply directly.
static MCSessionReplayHandler sessionReplay;

// The WindowServer session UUID changes on every login. Persisting the UUID we
// last prepared backups for lets the Helper distinguish "first start after
// login" from a mid-session Helper restart.
static NSString *MCLoginSessionIdentifier(void) {
    CFDictionaryRef session = CGSessionCopyCurrentDictionary();
    if (!session) {
        return nil;
    }
    NSDictionary *info = (__bridge_transfer NSDictionary *)session;

    NSString *uuid = info[@"CGSSessionUniqueSessionUUID"];
    if ([uuid isKindOfClass:NSString.class] && uuid.length > 0) {
        return uuid;
    }

    NSNumber *auditID = info[@"kCGSSessionAuditIDKey"];
    if ([auditID isKindOfClass:NSNumber.class]) {
        return [NSString stringWithFormat:@"audit-%@", auditID];
    }

    NSNumber *securityID = info[@"kSCSecuritySessionID"];
    if ([securityID isKindOfClass:NSNumber.class]) {
        return [NSString stringWithFormat:@"security-%@", securityID];
    }

    return nil;
}

// Shared by the app, CLI and Helper. Never restore another login's sheets.
NSURL *MCSessionBackupDirectory(void) {
    static NSURL *directory;
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    @synchronized (lock) {
        if (!directory) {
            NSString *session = MCLoginSessionIdentifier();
            if (!session.length || [session containsString:@"/"]) return nil;
            NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                                 inDomains:NSUserDomainMask].firstObject;
            directory = [[support URLByAppendingPathComponent:@"Mousecape/Backups" isDirectory:YES]
                         URLByAppendingPathComponent:session isDirectory:YES];
        }
        return directory;
    }
}

NSString *MCExplicitResetToken(void) {
    CFPreferencesSynchronize((__bridge CFStringRef)kMCDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    id token = MCDefault(@"MCExplicitResetToken");
    return [token isKindOfClass:NSString.class] ? token : nil;
}

BOOL MCLoginSessionNeedsSetup(void) {
    NSString *current = MCLoginSessionIdentifier();
    if (current.length == 0) {
        return NO;
    }
    id handled = MCDefault(MCPreferencesLastStartupSessionKey);
    return ![handled isKindOfClass:NSString.class] || ![handled isEqualToString:current];
}

void MCMarkLoginSessionHandled(void) {
    NSString *current = MCLoginSessionIdentifier();
    if (current.length == 0) {
        return;
    }
    MCSetDefault(current, MCPreferencesLastStartupSessionKey);
    CFPreferencesSynchronize((__bridge CFStringRef)kMCDomain,
                             kCFPreferencesCurrentUser,
                             kCFPreferencesAnyHost);
    MMLog("Session marker | session=%s status=handled", current.UTF8String);
}

BOOL MCSystemBackupExists(void) {
    return MCBackupExists(backupStringForIdentifier(@"com.apple.coregraphics.Arrow"));
}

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
    if (ident && (![ident isKindOfClass:NSString.class] || [ident containsString:@"/"] ||
                  [ident containsString:@".."] || [ident hasPrefix:@"."])) {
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

// A transient failure is cached for the lifetime of the process by
// AdaptiveCursorIPC. Wake/display replays may force one new probe for these
// statuses; unsupported-interface is treated as permanent and is not retried.
static BOOL MCIsRecoverableIPCStatus(NSString *status) {
    return [status isEqualToString:@"connection-unavailable"] ||
           [status isEqualToString:@"readback-failed"];
}

// Throttle forced recovery probes so repeated display reconfiguration callbacks
// cannot turn every wake/display event into a live registration probe.
static BOOL MCShouldAttemptIPCRecoveryNow(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    static NSTimeInterval lastAttempt;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    @synchronized (lock) {
        // Wall-clock time is intentional: systemUptime pauses during sleep, which
        // would suppress the first recovery attempt after waking from a long sleep.
        NSTimeInterval now = CFAbsoluteTimeGetCurrent();
        if (lastAttempt != 0 && now - lastAttempt < 30) {
            return NO;
        }
        lastAttempt = now;
        return YES;
    }
}

// Prepare the per-process capability (or force a recovery probe) on a background
// queue, then apply/reapply the *current* saved cape on the main thread. Re-resolving
// the path prevents a slow probe from overwriting a cape the user selected while
// preparation was in flight.
static void MCReapplyCapeAfterIPCPreparation(const char *trigger, NSString *user,
                                             NSTimeInterval startedAt, BOOL forceRecheck,
                                             BOOL freshApply) {
    NSString *triggerName = trigger ? [NSString stringWithUTF8String:trigger] : @"unknown";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        if (forceRecheck) {
            MMLog("Session apply | trigger=%s stage=recheck-ipc status=begin", triggerName.UTF8String);
            MCIPCRegistrationStatus(true);
        } else {
            MMLog("Session apply | trigger=%s stage=prepare-ipc status=begin", triggerName.UTF8String);
            MCIPCPrepareForLongAnimations();
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *path = appliedCapePathForUser(user);
            if (!path) {
                MMLog("Session apply | trigger=%s stage=resolve-cape status=skipped reason=no-cape-path", triggerName.UTF8String);
                return;
            }

            const char *mode = freshApply ? "fresh" : "reapply";
            MMLog("Session apply | trigger=%s mode=%s stage=apply-cape status=begin file=%s",
                  triggerName.UTF8String, mode, path.lastPathComponent.UTF8String);
            BOOL success = freshApply ? applyCapeAtPath(path) : applyCapeAtPathReapply(path);

            BOOL backupExists = freshApply ? MCSystemBackupExists() : NO;
            if (freshApply && success && backupExists) {
                MCMarkLoginSessionHandled();
            }
            MMLog("Session apply | trigger=%s mode=%s stage=apply-cape status=%s backup=%s elapsed_ms=%.1f",
                  triggerName.UTF8String, mode, success ? "success" : "failed",
                  freshApply ? (backupExists ? "present" : "missing") : "unchanged",
                  (NSProcessInfo.processInfo.systemUptime - startedAt) * 1000);
        });
    });
}

static void reapplySavedCape(const char *trigger, NSString *user) {
    if (sessionReplay) {
        sessionReplay([NSString stringWithUTF8String:trigger], nil);
        return;
    }
    NSTimeInterval startedAt = NSProcessInfo.processInfo.systemUptime;
    MMLog("Session apply | trigger=%s stage=resolve-cape status=begin", trigger);

    BOOL isStartup = strcmp(trigger, "helper-startup") == 0;
    BOOL freshApply = NO;
    if (isStartup) {
        NSString *session = MCLoginSessionIdentifier();
        // Only the first Helper start of a login session uses a fresh apply. A
        // mid-session restart must not reset to defaults just to rebuild backups.
        freshApply = MCLoginSessionNeedsSetup();
        MMLog("Helper startup | session=%s first=%s",
              session.length > 0 ? session.UTF8String : "(unknown)",
              freshApply ? "yes" : "no");
    }

    NSString *path = appliedCapePathForUser(user);
    if (!path) {
        MMLog("Session apply | trigger=%s stage=resolve-cape status=skipped reason=no-cape-path", trigger);
        if (freshApply) {
            // Nothing to apply, but this was still the first startup of the
            // session. Mark it handled so later Helper restarts use reapply.
            MCMarkLoginSessionHandled();
        }
        return;
    }

    BOOL longAnimation = NO;
    NSString *cachedStatus = MCIPCachedRegistrationStatus();

    // Only prepare/recover before applying when the first probe has not happened
    // yet, or when a recoverable failure may be retried. In the common verified
    // case this avoids reading the cape a second time on the main thread.
    BOOL needsStatusWork = cachedStatus == nil ||
        (!isStartup && MCIsRecoverableIPCStatus(cachedStatus));
    if (needsStatusWork) {
        longAnimation = MCCapeContainsLongAnimationAtPath(path);
    }

    // First use in this process: prepare on a background queue instead of letting
    // apply.m run the live probe on the main thread.
    BOOL needsPreparation = longAnimation && cachedStatus == nil;

    // A soft failure from an earlier login/session may clear on its own. Do not
    // force this during startup: the Helper's startup retry owns that path and
    // will reapply after a successful retry.
    BOOL needsRecovery = longAnimation && !needsPreparation && !isStartup &&
        MCIsRecoverableIPCStatus(cachedStatus) && MCShouldAttemptIPCRecoveryNow();

    if (needsPreparation || needsRecovery) {
        MCReapplyCapeAfterIPCPreparation(trigger, user, startedAt, needsRecovery, freshApply);
        return;
    }

    const char *mode = freshApply ? "fresh" : "reapply";
    MMLog("Session apply | trigger=%s mode=%s stage=apply-cape status=begin file=%s",
          trigger, mode, path.lastPathComponent.UTF8String);
    BOOL success = freshApply ? applyCapeAtPath(path) : applyCapeAtPathReapply(path);

    BOOL backupExists = freshApply ? MCSystemBackupExists() : NO;
    if (freshApply && success && backupExists) {
        MCMarkLoginSessionHandled();
    }
    MMLog("Session apply | trigger=%s mode=%s stage=apply-cape status=%s backup=%s elapsed_ms=%.1f",
          trigger, mode, success ? "success" : "failed",
          freshApply ? (backupExists ? "present" : "missing") : "unchanged",
          (NSProcessInfo.processInfo.systemUptime - startedAt) * 1000);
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

// A console user change can start a WindowServer session with no Mousecape
// backups. Create them before reapplying the saved theme so the backup captures
// system defaults rather than the theme. Existing sessions already have backups
// and only need the reapply.
static void reapplyForConsoleUserChange(NSString *user) {
    if (sessionReplay) {
        // The worker must create missing backups before replaying any cursor.
        sessionReplay(@"console-user-change", user);
        return;
    }
    if (!appliedCapePathForUser(user)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            reapplySavedCape("console-user-change", user);
        });
        return;
    }

    NSString *session = MCLoginSessionIdentifier();
    BOOL newSession = MCLoginSessionNeedsSetup() || !MCSystemBackupExists();
    if (!newSession) {
        if (session.length == 0) {
            MMLog("Session backup | trigger=console-user-change status=skipped reason=no-session-identifier");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            reapplySavedCape("console-user-change", user);
        });
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        MMLog("Session backup | trigger=console-user-change session=%s status=begin", session.UTF8String);
        if (!backupAllCursors() || !MCSystemBackupExists()) {
            MMLog("Session backup | trigger=console-user-change session=%s status=missing-abort", session.UTF8String);
            return;
        }
        MCMarkLoginSessionHandled();
        reapplySavedCape("console-user-change", user);
    });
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

    reapplyForConsoleUserChange((__bridge NSString *)currentConsoleUser);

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
    return startSessionMonitorWithReplay(nil);
}

const char *startSessionMonitorWithReplay(MCSessionReplayHandler replay) {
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

    sessionReplay = [replay copy];
    // The notification center retains this observer for the Helper's lifetime.
    observeSystemWake();
    MMLog("Session monitor | stage=subscribe-system-wake status=ready");
    CGError displayStatus = CGDisplayRegisterReconfigurationCallback(reconfigurationCallback, NULL);
    MMLog("Session monitor | stage=subscribe-display-change status=%s CGError=%d",
          displayStatus == kCGErrorSuccess ? "ready" : "failed", displayStatus);

    if (!replay) reapplySavedCape("helper-startup", NSUserName());
    BOOL scaleRestored = setCursorScale(defaultCursorScale());
    MMLog("Session monitor | stage=restore-scale status=%s", scaleRestored ? "success" : "failed");

    CFRunLoopAddSource(CFRunLoopGetMain(), rls, kCFRunLoopDefaultMode);
    // The main run loop retains the source, which in turn retains the store.
    CFRelease(rls);
    CFRelease(store);
    MMLog("Session monitor | stage=attach-run-loop-source status=ready");

    return displayStatus == kCGErrorSuccess ? "ready" : "display-subscription-failed";
}
