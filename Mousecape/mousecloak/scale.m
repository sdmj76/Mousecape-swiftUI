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

static float readCursorScale(CGSConnectionID connection) {
    if (connection == kCGSNullConnectionID) {
        MMLog(RED "Cannot read cursor scale without a WindowServer connection" RESET);
        return NAN;
    }
    float value = NAN;
    CGError err = CGSGetCursorScale(connection, &value);
    if (err != kCGErrorSuccess || !isfinite(value) || value <= 0) {
        MMLog(RED "Failed to read cursor scale (CGError %d, value %.9g)" RESET, err, value);
        return NAN;
    }
    return value;
}

float cursorScale(void) {
    return readCursorScale(CGSMainConnectionID());
}

float defaultCursorScale(void) {
    CFPreferencesSynchronize((__bridge CFStringRef)kMCDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    id value = MCDefault(MCPreferencesCursorScaleKey);
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) {
        if (value) MMLog(YELLOW "Ignoring non-numeric cursor scale preference" RESET);
        return 1.0f;
    }
    double scale = [value doubleValue];
    if (!isfinite(scale) || scale < 1.0 || scale > 16.0) {
        MMLog(YELLOW "Ignoring out-of-range cursor scale preference %.9g" RESET, scale);
        return 1.0f;
    }
    return (float)scale;
}

BOOL setCursorScale(float dbl) {
    if (!isfinite(dbl) || dbl <= 0 || dbl > 16) {
        MMLog(BOLD RED "Invalid cursor scale %.9g (must be 0 < scale <= 16)" RESET, dbl);
        return NO;
    }

    // Apply via the CGS private API (immediate, session-scoped effect).
    // We intentionally no longer write com.apple.universalaccess /
    // mouseDriverCursorSize: that write is denied on modern macOS (sandbox)
    // and only mirrored the System Settings "pointer size" slider, which is
    // cosmetic. Mousecape persists its own scale via MCPreferencesCursorScaleKey.
    CGSConnectionID connection = CGSMainConnectionID();
    if (connection == kCGSNullConnectionID) {
        MMLog(RED "Cannot set cursor scale %.9g without a WindowServer connection" RESET, dbl);
        return NO;
    }
    CGError err = CGSSetCursorScale(connection, dbl);
    if (err != kCGErrorSuccess) {
        MMLog(RED "Failed to set cursor scale %.9g (CGError %d)" RESET, dbl, err);
        return NO;
    }

    float actual = readCursorScale(connection);
    // Allow small differences when WindowServer quantizes the requested value.
    float tolerance = 1e-4f * fmaxf(1.0f, fmaxf(actual, dbl));
    if (!isfinite(actual) || fabsf(actual - dbl) > tolerance) {
        MMLog(RED "Cursor scale verification failed | requested=%.9g readback=%.9g" RESET, dbl, actual);
        return NO;
    }
    MMLog(GREEN "Cursor scale verified | requested=%.9g readback=%.9g" RESET, dbl, actual);
    return YES;
}
