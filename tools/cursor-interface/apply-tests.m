// Offline preflight only. Do not call reset, registration or system backup code.
#import <Cocoa/Cocoa.h>
#import "apply.h"
#include <assert.h>

int main(void) {
    @autoreleasepool {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:24 pixelsHigh:24 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        memset(rep.bitmapData, 255, rep.bytesPerRow * rep.pixelsHigh);
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        NSMutableDictionary *entry = [@{@"FrameCount": @1, @"FrameDuration": @0,
            @"HotSpotX": @0, @"HotSpotY": @0, @"PointsWide": @8, @"PointsHigh": @8,
            @"Representations": @[]} mutableCopy];
        NSMutableDictionary *cape = [@{@"Identifier": @"local.test", @"CapeName": @"Test",
                                       @"Cursors": @{}} mutableCopy];
        assert(!MCCapeHasApplicableCursor(cape));
        cape[@"Cursors"] = @{@"com.apple.coregraphics.Arrow": entry};
        assert(!MCCapeHasApplicableCursor(cape));
        entry[@"Representations"] = @[[NSData data], @"bad"];
        assert(!MCCapeHasApplicableCursor(cape));
        entry[@"Representations"] = @[[NSData data], png];
        assert(MCCapeHasApplicableCursor(cape));
        for (id count in @[@0, @-1, @1.5, @513, @5, @"1", @YES]) {
            entry[@"FrameCount"] = count;
            assert(!MCCapeHasApplicableCursor(cape));
        }
        entry[@"FrameCount"] = @1;
        entry[@"HotSpotX"] = @8;
        assert(!MCCapeHasApplicableCursor(cape));
        entry[@"HotSpotX"] = @0;
        entry[@"FrameDuration"] = @(NAN);
        assert(!MCCapeHasApplicableCursor(cape));
        puts("PASS: empty, unreadable, 3x, malformed timing, frame geometry and hotspot preflight");
    }
    return 0;
}
