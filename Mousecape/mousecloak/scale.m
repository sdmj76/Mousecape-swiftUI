//
//  scale.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/2/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "scale.h"
#import "MCPrefs.h"
#import "MCDefs.h"
#import "CGSCursor.h"
#import <math.h>
#import <Foundation/Foundation.h>

float cursorScale(void) {
    float value;
    CGSGetCursorScale(CGSMainConnectionID(), &value);
    return value;
}

float defaultCursorScale(void) {
    float scale = [MCDefault(MCPreferencesCursorScaleKey) floatValue];
    // Ensure scale is at least 1.0 (system only supports magnification, not shrinking)
    if (scale < 1.0 || scale > 16)
        scale = 1;
    return scale;
}

BOOL setCursorScale(float dbl) {
    if (!isfinite(dbl) || dbl <= 0 || dbl > 16) {
        MMLog(BOLD RED "Invalid cursor scale (must be 0 < scale <= 16)" RESET);
        return NO;
    }

    // Apply via the CGS private API (immediate, session-scoped effect).
    // We intentionally no longer write com.apple.universalaccess /
    // mouseDriverCursorSize: that write is denied on modern macOS (sandbox)
    // and only mirrored the System Settings "pointer size" slider, which is
    // cosmetic. Mousecape persists its own scale via MCPreferencesCursorScaleKey.
    CGError err = CGSSetCursorScale(CGSMainConnectionID(), dbl);
    if (err == noErr) {
        MMLog(GREEN "Cursor scale set to %.1fx" RESET, dbl);
        return YES;
    }

    MMLog(RED "Failed to set cursor scale (CGError %d)!" RESET, err);
    return NO;
}
