#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "NativeCursorBridge.h"
#import "MCLogger.h"
#include "entry-comparison.h"
#include <dlfcn.h>
#include <math.h>

typedef int (*MainConnection)(void);
typedef CGError (*RegisterImages)(int, const char *, bool, bool, CGSize, CGPoint,
                                  NSUInteger, CGFloat, CFArrayRef, int *);
typedef CGError (*CopyImages)(int, const char *, CGSize *, CGPoint *, NSUInteger *,
                              CGFloat *, CFArrayRef *);

static const CGFloat interval = 1.0 / 30;
static const CGSize testSize = {16, 12};
static const CGPoint testHotSpot = {3, 5};

// Send bridge diagnostics to the report without touching app logging preferences.
void MCLoggerWrite(const char *format, ...) {
    va_list args;
    va_start(args, format);
    vprintf(format, args);
    va_end(args);
    putchar('\n');
}

static CGError registerNative(int connection, const char *name, bool global, bool instantly,
                              CGSize size, CGPoint point, NSUInteger frames, CGFloat duration,
                              CFArrayRef images, int *seed) {
    return NativeRegisterCursor(connection, name, global, instantly, size, point, frames,
                                duration, (__bridge NSArray *)images, seed);
}

static CGContextRef newBitmap(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, width, height, 8, width * 4, space,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return ctx;
}

static NSData *pixels(CGImageRef image) {
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    CGContextRef ctx = newBitmap(width, height);
    if (!ctx) return nil;
    CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), image);
    NSData *data = [NSData dataWithBytes:CGBitmapContextGetData(ctx) length:width * height * 4];
    CGContextRelease(ctx);
    return data;
}

static bool hasMatchingSheet(CGImageRef expected, NSArray *received) {
    for (id item in received) {
        CGImageRef image = (__bridge CGImageRef)item;
        if (CFGetTypeID(image) == CGImageGetTypeID() &&
            CGImageGetWidth(image) == CGImageGetWidth(expected) &&
            CGImageGetHeight(image) == CGImageGetHeight(expected) &&
            [pixels(expected) isEqualToData:pixels(image)]) return true;
    }
    return false;
}

static bool readCursor(CopyImages copy, int connection, const char *name, NSUInteger expected,
                       NSArray *expectedSheets) {
    CGSize size = CGSizeZero;
    CGPoint hotSpot = CGPointZero;
    NSUInteger frames = 0;
    CGFloat duration = 0;
    CFArrayRef images = NULL;
    CGError error = copy(connection, name, &size, &hotSpot, &frames, &duration, &images);
    NSArray *received = CFBridgingRelease(images);
    if (error) {
        printf("readback_error=%d\n", error);
        return false;
    }
    printf("actual_frames=%lu interval_s=%.9f", (unsigned long)frames, duration);
    if (duration > 0) printf(" nominal_fps=%.2f", 1.0 / duration);
    bool matches = frames == expected && fabs(duration - interval) < 1e-5;
    if (expected) {
        bool geometry = CGSizeEqualToSize(size, testSize) && CGPointEqualToPoint(hotSpot, testHotSpot);
        NSUInteger matched = 0;
        for (id item in expectedSheets)
            if (hasMatchingSheet((__bridge CGImageRef)item, received)) ++matched;
        matches = matches && geometry && matched == expectedSheets.count;
        printf(" geometry=%s sheets_matched=%lu/%lu match=%s", geometry ? "match" : "mismatch",
               (unsigned long)matched, (unsigned long)expectedSheets.count, matches ? "yes" : "no");
    }
    putchar('\n');
    return matches;
}

static CGImageRef newTestSheet(NSUInteger frames, NSUInteger scale) {
    size_t width = testSize.width * scale, height = testSize.height * scale;
    CGContextRef ctx = newBitmap(width, height * frames);
    if (!ctx) return NULL;
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, width, height * frames));
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    for (NSUInteger i = 0; i < frames; ++i) {
        for (NSUInteger bit = 0; bit < 8; ++bit) {
            if (i & (1u << bit))
                CGContextFillRect(ctx, CGRectMake(bit * scale, i * height, scale, scale));
        }
    }
    CGImageRef sheet = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return sheet;
}

static bool checkRegistration(RegisterImages reg, CopyImages copy, int connection, NSUInteger frames) {
    NSMutableArray *images = [NSMutableArray array];
    for (NSUInteger scale = 1; scale <= 2; ++scale) {
        CGImageRef sheet = newTestSheet(frames, scale);
        if (!sheet) return false;
        [images addObject:CFBridgingRelease(sheet)];
    }
    // Fixed per-frame name: re-running the diagnostic reuses the registration
    // instead of leaving an extra temporary cursor behind each time.
    NSString *name = [NSString stringWithFormat:@"org.mousecape.diagnostic.%lu", (unsigned long)frames];
    int seed = 0;
    printf("temporary_cursor requested_frames=%lu\n", (unsigned long)frames);
    fflush(stdout);
    CGError error = reg(connection, name.UTF8String, false, false, testSize,
                        testHotSpot, frames, interval, (__bridge CFArrayRef)images, &seed);
    printf("result requested_frames=%lu register_error=%d ", (unsigned long)frames, error);
    if (error) {
        puts("readback=skipped");
        return false;
    }
    return readCursor(copy, connection, name.UTF8String, frames, images);
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IOLBF, 0);
        void *sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
                           RTLD_LAZY | RTLD_LOCAL);
        // macOS 26/27 use Images2; macOS 14/15 use the legacy Images entry.
        void *entry = sky ? dlsym(sky, "SLSRegisterCursorWithImages2") : NULL;
        const char *entryName = "SLSRegisterCursorWithImages2";
        if (!entry && sky) {
            entry = dlsym(sky, "SLSRegisterCursorWithImages");
            entryName = "SLSRegisterCursorWithImages";
        }
        printf("probe_schema=3 skylight=%s sls_register_entry=%s\n", sky ? "loaded" : "missing",
               entry ? entryName : "missing");
        printEntryComparison(entry, entryName);
        MainConnection connect = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
        RegisterImages reg = dlsym(RTLD_DEFAULT, "CGSRegisterCursorWithImages");
        CopyImages copy = dlsym(RTLD_DEFAULT, "CGSCopyRegisteredCursorImages");
        printf("CGSMainConnectionID=%s CGSRegisterCursorWithImages=%s CGSCopyRegisteredCursorImages=%s\n",
               connect ? "present" : "missing", reg ? "present" : "missing", copy ? "present" : "missing");
        const char *bridgeStatus = NativeCursorFullFrameStatus();
        printf("mousecape_bridge=%s\n", bridgeStatus);
        if (strcmp(bridgeStatus, "available") != 0)
            puts("bridge_test=skipped 当前桥接未启用，底层长动画能力待定。");
        if (!connect || !copy) return 2;
        int connection = connect();
        if (!connection) {
            puts("windowserver=unavailable");
            return 2;
        }
        for (NSString *name in @[@"com.apple.coregraphics.Arrow", @"com.apple.coregraphics.IBeam"]) {
            printf("current cursor=%s ", name.UTF8String);
            readCursor(copy, connection, name.UTF8String, 0, nil);
        }
        puts("测试普通注册入口");
        bool baseline = reg && checkRegistration(reg, copy, connection, 24);
        if (!baseline) {
            puts("普通注册入口的 24 帧对照未通过，长动画能力待定。");
        } else {
            bool boundary = checkRegistration(reg, copy, connection, 25);
            bool longAnimation = checkRegistration(reg, copy, connection, 206);
            printf("普通注册入口回读验证  25 帧=%s  206 帧=%s\n",
                   boundary ? "通过" : "未通过", longAnimation ? "通过" : "未通过");
        }
        if (NativeCursorSupportsFullFrames()) {
            puts("测试 Mousecape 完整帧桥接");
            bool passed = true;
            for (NSNumber *count in @[@1, @24, @25, @206, @512]) {
                bool matches = checkRegistration(registerNative, copy, connection, count.unsignedIntegerValue);
                passed = matches && passed;
            }
            printf("bridge_test=%s\n", passed ? "verified" : "failed");
            if (!passed) return 2;
        }
        return baseline ? 0 : 2;
    }
}
