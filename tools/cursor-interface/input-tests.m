// All cases must fail metadata validation before resolving any private API.
#import <Cocoa/Cocoa.h>
#import "NativeCursorBridge.h"
#include <math.h>

static void requireRejected(CGSize size, CGPoint hotspot, NSUInteger frames, double duration) {
    int seed = 0;
    // Deliberately invalid image object: metadata rejection must happen first.
    CGError error = NativeRegisterCursor(0, "org.mousecape.invalid-input", false, false,
        size, hotspot, frames, duration, @[[NSNull null]], &seed);
#if defined(__arm64__)
    if (error != kCGErrorIllegalArgument) {
        fprintf(stderr, "FAIL: invalid metadata was not rejected (%d)\n", error);
        exit(1);
    }
#else
    if (error != kCGErrorNotImplemented) exit(1);
#endif
}

int main(void) { @autoreleasepool {
    CGSize size = CGSizeMake(16, 16);
    CGPoint hotspot = CGPointMake(1, 1);
    requireRejected(CGSizeMake(NAN, 16), hotspot, 25, 1.0 / 30);
    requireRejected(CGSizeMake(16, INFINITY), hotspot, 25, 1.0 / 30);
    requireRejected(size, CGPointMake(NAN, 1), 25, 1.0 / 30);
    requireRejected(size, CGPointMake(1, INFINITY), 25, 1.0 / 30);
    requireRejected(size, hotspot, 0, 1.0 / 30);
    requireRejected(size, hotspot, 513, 1.0 / 30);
    requireRejected(size, hotspot, 25, NAN);
    requireRejected(size, hotspot, 25, -1);
    requireRejected(size, CGPointMake(16, 1), 25, 1.0 / 30);
    puts("PASS: non-finite geometry, invalid timing, frame counts and hotspots rejected before IPC");
    return 0;
}}
