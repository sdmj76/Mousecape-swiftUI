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
#import <float.h>
#import <math.h>
#import <Foundation/Foundation.h>

static float readCursorScale(CGSConnectionID connection) {
    float value = NAN;
    CGError err = CGSGetCursorScale(connection, &value);
    if (err != kCGErrorSuccess || !isfinite(value) || value <= 0) {
        MMLog(RED "Failed to read cursor scale (CGError %d, value %.3f)" RESET, err, value);
        return NAN;
    }
    return value;
}

float cursorScale(void) {
    return readCursorScale(CGSMainConnectionID());
}

float defaultCursorScale(void) {
    float scale = [MCDefault(MCPreferencesCursorScaleKey) floatValue];
    // Ensure scale is at least 1.0 (system only supports magnification, not shrinking)
    if (!isfinite(scale) || scale < 1.0 || scale > 16)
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
    CGSConnectionID connection = CGSMainConnectionID();
    CGError err = CGSSetCursorScale(connection, dbl);
    if (err != kCGErrorSuccess) {
        MMLog(RED "Failed to set cursor scale (CGError %d)!" RESET, err);
        return NO;
    }

    float actual = readCursorScale(connection);
    if (!isfinite(actual)) return NO;
    if (fabsf(actual - dbl) > FLT_EPSILON * fmaxf(actual, dbl)) {
        MMLog(RED "Cursor scale mismatch: requested %.6f, read %.6f" RESET, dbl, actual);
        return NO;
    }
    MMLog(GREEN "Cursor scale set to %.2fx" RESET, actual);
    return YES;
}
