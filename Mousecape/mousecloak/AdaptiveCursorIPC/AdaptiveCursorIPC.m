#import "AdaptiveCursorIPC.h"
#import "../NativeCursorBridge.h"
#import "../MCLogger.h"
#include <dlfcn.h>
#include <math.h>
typedef int (*MainConnection)(void);
typedef CGError (*RegisterImages)(int, const char *, bool, bool, CGSize, CGPoint,
                                  NSUInteger, CGFloat, CFArrayRef, int *);
typedef CGError (*CopyImages)(int, const char *, CGSize *, CGPoint *, NSUInteger *,
                              CGFloat *, CFArrayRef *);

static const CGFloat interval = 1.0 / 60;
static const CGSize testSize = {16, 12};
static const CGPoint testHotSpot = {3, 5};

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

static CGImageRef CF_RETURNS_RETAINED newTestSheet(NSUInteger frames, NSUInteger scale) {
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


static BOOL verifyFrames(RegisterImages reg, CopyImages copy, int connection, NSUInteger frames,
                         NSString *path) {
    NSMutableArray *sheets = [NSMutableArray new];
    for (NSUInteger scale = 1; scale <= 2; ++scale) {
        CGImageRef image = newTestSheet(frames, scale);
        if (!image) return NO;
        [sheets addObject:CFBridgingRelease(image)];
    }
    // Reuse one name per frame count so repeated capability checks overwrite the
    // same non-global probe cursor instead of accumulating registrations in
    // WindowServer (there is no per-name unregister API, and clearing all cursors
    // would also remove the cursors the app has applied).
    NSString *name = [NSString stringWithFormat:@"org.mousecape.verify.%lu", (unsigned long)frames];
    int seed = 0;
    CGError error = reg(connection, name.UTF8String, false, false, testSize, testHotSpot,
                        frames, interval, (__bridge CFArrayRef)sheets, &seed);
    if (error) {
        MCLoggerWrite("Adaptive IPC | path=%s stage=register frames=%lu error=%d", path.UTF8String, (unsigned long)frames, error);
        return NO;
    }
    CGSize size = CGSizeZero;
    CGPoint hotspot = CGPointZero;
    NSUInteger count = 0;
    CGFloat duration = 0;
    CFArrayRef images = NULL;
    error = copy(connection, name.UTF8String, &size, &hotspot, &count, &duration, &images);
    NSArray *received = CFBridgingRelease(images);
    BOOL matches = !error && count == frames && fabs(duration - interval) < 1e-5 &&
        CGSizeEqualToSize(size, testSize) && CGPointEqualToPoint(hotspot, testHotSpot);
    for (id image in sheets) {
        if (!matches || !hasMatchingSheet((__bridge CGImageRef)image, received)) { matches = NO; break; }
    }
    MCLoggerWrite("Adaptive IPC | path=%s stage=readback expected=%lu actual=%lu interval=%.9f match=%s error=%d",
                  path.UTF8String, (unsigned long)frames, (unsigned long)count, duration, matches ? "yes" : "no", error);
    return matches;
}

static BOOL verifyPath(RegisterImages reg, CopyImages copy, int connection, NSString *path) {
    for (NSNumber *frames in @[@24, @25, @206]) {
        if (!verifyFrames(reg, copy, connection, frames.unsignedIntegerValue, path)) return NO;
    }
    return YES;
}

static RegisterImages verifiedRegistration;
static NSString *status;
static NSObject *lockObject(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

// Called with lock held. A new process always repeats the live test, so no stale
// address or success from a previous login or OS build can authorize a call.
static NSString *detect(void) {
    verifiedRegistration = NULL;
    MainConnection connect = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    CopyImages copy = dlsym(RTLD_DEFAULT, "CGSCopyRegisteredCursorImages");
    RegisterImages standard = dlsym(RTLD_DEFAULT, "CGSRegisterCursorWithImages");
    int connection = connect ? connect() : 0;
    if (!copy || !connection) return @"connection-unavailable";
    if (standard && verifyPath(standard, copy, connection, @"system")) {
        verifiedRegistration = standard;
        return @"verified-system";
    }
    const char *bridge = NativeCursorFullFrameStatus();
    MCLoggerWrite("Adaptive IPC | stage=bridge-lookup result=%s", bridge);
    if (strcmp(bridge, "available") != 0) return @"unsupported-interface";
    if (!verifyPath(registerNative, copy, connection, @"native")) return @"readback-failed";
    verifiedRegistration = registerNative;
    return @"verified-native";
}

NSString *MCIPCRegistrationStatus(BOOL recheck) {
    @synchronized (lockObject()) {
        if (!status || recheck) {
            MCLoggerWrite("Adaptive IPC | stage=detect trigger=%s", recheck ? "recheck" : "first-use");
            status = detect();
            MCLoggerWrite("Adaptive IPC | stage=complete result=%s", status.UTF8String);
        }
        return status;
    }
}

NSString * _Nullable MCIPCachedRegistrationStatus(void) {
    @synchronized (lockObject()) {
        return status;
    }
}

void MCIPCPrepareForLongAnimations(void) {
    @synchronized (lockObject()) {
        // Only the first use probes; reuse a cached success or failure afterwards.
        if (!status) MCIPCRegistrationStatus(NO);
    }
}

BOOL MCIPCSupportsLongAnimations(void) {
    return [MCIPCRegistrationStatus(NO) hasPrefix:@"verified-"];
}

CGError MCIPCRegister(int connection, const char *name, bool global, bool instantly,
                      CGSize size, CGPoint hotspot, NSUInteger frames, CGFloat duration,
                      NSArray *images, int *seed) {
    RegisterImages reg;
    @synchronized (lockObject()) {
        MCIPCRegistrationStatus(NO);
        reg = verifiedRegistration;
    }
    return reg ? reg(connection, name, global, instantly, size, hotspot, frames, duration,
                     (__bridge CFArrayRef)images, seed) : kCGErrorNotImplemented;
}
