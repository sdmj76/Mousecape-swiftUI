//
//  HelperBridge.m
//  MousecapeHelper
//
//  Bridge between Swift and ObjC - imports all complex headers
//

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "../mousecloak/listen.h"
#import "../mousecloak/apply.h"
#import "../mousecloak/MCPrefs.h"
#import "../mousecloak/restore.h"
#import "../mousecloak/CGSInternal/CGSCursor.h"
#import "../mousecloak/CGSInternal/CGSConnection.h"

// These functions are already provided by the .m files added to the target
// This file just ensures proper linking

// Get last applied cape path from preferences
const char* MCPrefsGetLastAppliedCapePath(void) {
    static char buffer[1024]; // Static buffer to persist after function returns

    // Read from app-wide preferences (kCFPreferencesAnyHost, same domain as AppState writes to)
    CFPropertyListRef value = CFPreferencesCopyValue(
        CFSTR("MCAppliedCursor"),
        CFSTR("com.sdmj76.Mousecape"),
        kCFPreferencesCurrentUser,
        kCFPreferencesAnyHost
    );

    if (value) {
        NSString *path = (__bridge_transfer NSString *)value;
        if (path) {
            strncpy(buffer, [path UTF8String], sizeof(buffer) - 1);
            buffer[sizeof(buffer) - 1] = '\0'; // Ensure null termination
            return buffer;
        }
    }

    return NULL;
}

// Reset cursors to system default
void ResetCursorsToDefault(void) {
    // Use the same function as main app
    resetAllCursors();
}

bool ApplyCapeAtPathReapply(const char* path) {
    if (!path) {
        return false;
    }

    NSString *capePath = [NSString stringWithUTF8String:path];
    if (!capePath) {
        return false;
    }

    return applyCapeAtPathReapply(capePath);
}

bool ApplyCapeAtPath(const char* path) {
    if (!path) {
        return false;
    }

    NSString *capePath = [NSString stringWithUTF8String:path];
    if (!capePath) {
        return false;
    }

    return applyCapeAtPath(capePath);
}
