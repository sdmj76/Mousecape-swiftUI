//
//  restore.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "restore.h"
#import "backup.h"
#import "apply.h"
#import "MCPrefs.h"
#import "MCDefs.h"
#import <math.h>

NSString *restoreStringForIdentifier(NSString *identifier) {
    NSString *prefix = @"com.sdmj76.mousecape.backup.";
    if ([identifier hasPrefix:prefix] && identifier.length > prefix.length) {
        return [identifier substringFromIndex:prefix.length];
    }
    return identifier;
}

void restoreCursorForIdentifier(NSString *ident) {
    MMLog("  Restoring: %s", ident.UTF8String);
    bool registered = false;
    MCIsCursorRegistered(CGSMainConnectionID(), (char *)ident.UTF8String, &registered);

    NSString *restoreIdent = restoreStringForIdentifier(ident);
    NSURL *url = MCAnimationBackupURL(ident);
    BOOL archived = [url checkResourceIsReachableAndReturnError:nil];
    NSDictionary *cape = archived ? MCReadAnimationBackup(url) : capeWithIdentifier(ident);

    MMLog("    Restore target: %s, registered: %s, cape: %s",
          restoreIdent.UTF8String,
          registered ? "YES" : "NO",
          cape ? "YES" : "NO");

    BOOL restored = NO;
    if (cape && (registered || archived)) {
        restored = applyCapeForIdentifier(cape, restoreIdent, YES, YES);
        MMLog("    Restore result: %s", restored ? "SUCCESS" : "FAILED");
    } else {
        MMLog("    Skipped - no cape or not registered");
    }

    // Only delete a backup once the restored registration matches it. A failed
    // restore (or a 24-frame compatibility copy) must keep the backup so the
    // next apply cannot replace it with the currently applied theme.
    BOOL verified = NO;
    if (restored) {
        NSDictionary *readback = capeWithIdentifier(restoreIdent);
        if (readback) {
            NSUInteger expectedFrames = [cape[MCCursorDictionaryFrameCountKey] unsignedIntegerValue];
            NSUInteger actualFrames = [readback[MCCursorDictionaryFrameCountKey] unsignedIntegerValue];
            CGFloat expectedInterval = [cape[MCCursorDictionaryFrameDuratiomKey] doubleValue];
            CGFloat actualInterval = [readback[MCCursorDictionaryFrameDuratiomKey] doubleValue];
            verified = expectedFrames == actualFrames && fabs(actualInterval - expectedInterval) < 1e-6;
            MMLog("    Restore verification | status=%s expected_frames=%lu actual_frames=%lu expected_interval=%.9f actual_interval=%.9f",
                  verified ? "match" : "mismatch",
                  (unsigned long)expectedFrames, (unsigned long)actualFrames,
                  expectedInterval, actualInterval);
        } else {
            MMLog("    Restore verification | status=failed (readback unavailable)");
        }
    }

    if (verified && registered) {
        // The backup is registered globally, so it must also be removed globally.
        // Passing false returns success on current macOS but leaves the backup
        // registered, which prevents backupAllCursors from ever refreshing it.
        CGError removeError = CGSRemoveRegisteredCursor(CGSMainConnectionID(),
                                                        (char *)ident.UTF8String, true);
        MMLog("    Removed backup cursor | status=%s CGError=%d",
              removeError == kCGErrorSuccess ? "success" : "failed", removeError);
        if (removeError != kCGErrorSuccess) return;
    }
    if (verified && archived) {
        if (![NSFileManager.defaultManager removeItemAtURL:url error:nil]) {
            MMLog("Failed to remove verified backup %s", ident.UTF8String);
        }
    } else if (!verified && (archived || registered)) {
        MMLog("    Kept backup cursor | reason=unverified-restore");
    }
}

void resetAllCursors(void) {
    CGSConnectionID cid = CGSMainConnectionID();
    BOOL hidden = CGSHideCursor(cid) == kCGErrorSuccess;
    @try {
        // Fresh apply invokes the inner reset directly. Only an explicit reset
        // cancels a pending retry in another process.
        MCSetDefault(NSUUID.UUID.UUIDString, @"MCExplicitResetToken");
        MCResetAllCursorsWhileHidden();
    } @finally {
        if (hidden) CGSShowCursor(cid);
    }
}

BOOL MCResetAllCursorsWhileHidden(void) {
    MMLog("=== resetAllCursors ===");

    // Save current scale settings
    float originalScale;
    CGSGetCursorScale(CGSMainConnectionID(), &originalScale);
    id originalScalePref = MCDefault(MCPreferencesCursorScaleKey);

    // Temporarily set scale to 1.0 to ensure system cursors are restored
    // at their original size, not scaled by the current preference
    MCSetDefault(@1.0, MCPreferencesCursorScaleKey);
    CGSSetCursorScale(CGSMainConnectionID(), 1.0);

    // Restore all cursors (default + synonyms)
    MMLog("--- Restoring all cursors ---");
    MCEnumerateAllCursorIdentifiers(^(NSString *name) {
        restoreCursorForIdentifier(backupStringForIdentifier(name));
    });

    // Restore auxiliary/core cursors
    MMLog("--- Restoring core cursors ---");
    CGError err = CoreCursorUnregisterAll(CGSMainConnectionID());
    MMLog("CoreCursorUnregisterAll result: %d", err);

    if (err == 0) {
        MCSetDefault(NULL, MCPreferencesAppliedCursorKey);

        for (int x = 0; x < 45; x++) {
            CoreCursorSet(CGSMainConnectionID(), x);
        }

        MMLog(BOLD GREEN "Successfully restored all cursors." RESET);
    } else {
        MMLog(BOLD RED "Received an error while restoring core cursors." RESET);
    }

    // Restore original scale settings
    CGSSetCursorScale(CGSMainConnectionID(), originalScale);
    MCSetDefault(originalScalePref, MCPreferencesCursorScaleKey);

    MMLog("=== resetAllCursors complete ===");
    return err == kCGErrorSuccess;
}
