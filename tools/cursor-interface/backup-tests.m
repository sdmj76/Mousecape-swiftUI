// Offline WindowServer stand-in. Only the temporary test directory is written.
#import "MCDefs.h"
#import "backup.h"
#import "restore.h"
#import "apply.h"
#import "listen.h"
#import "AdaptiveCursorIPC/AdaptiveCursorIPC.h"
#import <assert.h>

const NSUInteger MCMaxFrameCount = 512;
const NSString *MCCursorDictionaryFrameCountKey = @"frames";
const NSString *MCCursorDictionaryFrameDuratiomKey = @"interval";
const NSString *MCCursorDictionaryPointsWideKey = @"width";
const NSString *MCCursorDictionaryPointsHighKey = @"height";
const NSString *MCCursorDictionaryHotSpotXKey = @"x";
const NSString *MCCursorDictionaryHotSpotYKey = @"y";
const NSString *MCCursorDictionaryRepresentationsKey = @"images";

static NSMutableDictionary *registry;
static NSURL *directory;
static NSString *status;
static BOOL fallback, failWrite, changeInterval;
static NSString *const arrow = @"com.apple.coregraphics.Arrow";
static NSString *const waitCursor = @"com.apple.coregraphics.Wait";

BOOL MCLoggerShouldLog(void) { return NO; }
void MCLoggerWrite(const char *format, ...) {}
NSURL *MCSessionBackupDirectory(void) { return directory; }
CGSConnectionID CGSMainConnectionID(void) { return 0; }
CGError MCIsCursorRegistered(CGSConnectionID cid, char *name, bool *registered) {
    *registered = registry[@(name)] != nil;
    return kCGErrorSuccess;
}
CGError CGSRemoveRegisteredCursor(CGSConnectionID cid, char *name, bool global) {
    assert(global);
    [registry removeObjectForKey:@(name)];
    return kCGErrorSuccess;
}
void MCEnumerateAllCursorIdentifiers(void (NS_NOESCAPE ^block)(NSString *)) {
    block(arrow);
    block(waitCursor);
}
NSDictionary *capeWithIdentifier(NSString *identifier) { return registry[identifier]; }
NSString *MCIPCachedRegistrationStatus(void) { return status; }
CGError MCIPCRegister(int connection, const char *name, bool global, bool instantly,
                      CGSize size, CGPoint hotspot, NSUInteger frames, CGFloat interval,
                      NSArray *images, int *seed) {
    assert(global && frames > 24);
    if (fallback) return kCGErrorFailure;
    registry[@(name)] = registry[waitCursor];
    return kCGErrorSuccess;
}
BOOL MCWriteBinaryPlist(NSDictionary *plist, NSString *path, BOOL atomic) {
    assert(atomic && [path hasPrefix:directory.path]);
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return !failWrite && [data writeToFile:path atomically:atomic];
}
BOOL applyCapeForIdentifier(NSDictionary *cursor, NSString *name, BOOL restore, BOOL animate) {
    assert(restore && animate);
    NSMutableDictionary *copy = cursor.mutableCopy;
    if (fallback && [copy[@"frames"] integerValue] > 24) copy[@"frames"] = @24;
    if (changeInterval) copy[@"interval"] = @0.1;
    registry[name] = copy;
    return YES;
}

static id sheetForScale(NSUInteger frames, size_t side) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, side, frames * side, 8, side * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 2, 2));
    CGImageRef sheet = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return CFBridgingRelease(sheet);
}

static NSDictionary *sample(NSUInteger frames) {
    return @{@"frames": @(frames), @"interval": @0.03, @"width": @2, @"height": @2,
             @"x": @0, @"y": @0, @"images": @[sheetForScale(frames, 2), sheetForScale(frames, 4)]};
}

int main(int argc, char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        directory = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSString *savedArrow = backupStringForIdentifier(arrow);
        NSString *savedWait = backupStringForIdentifier(waitCursor);
        registry = [@{savedArrow: sample(1), arrow: sample(2), waitCursor: sample(24)} mutableCopy];
        assert(backupAllCursors());
        assert([registry[savedArrow][@"frames"] integerValue] == 1);
        assert([registry[savedWait][@"frames"] integerValue] == 24);
        restoreCursorForIdentifier(savedWait);
        assert(!MCBackupExists(savedWait));
        for (NSNumber *count in @[@25, @206, @512]) {
            NSUInteger frames = count.unsignedIntegerValue;
            registry[waitCursor] = sample(frames);
            status = frames == 25 ? nil : @"verified-native";
            fallback = YES;
            assert(backupAllCursors());
            NSURL *url = MCAnimationBackupURL(savedWait);
            NSDictionary *original = MCReadAnimationBackup(url);
            assert([original[@"frames"] isEqual:count]);
            assert(CGImageGetHeight((__bridge CGImageRef)original[@"images"][0]) == frames * 2);
            assert(CGImageGetHeight((__bridge CGImageRef)original[@"images"][1]) == frames * 4);
            restoreCursorForIdentifier(savedWait);
            assert(MCBackupExists(savedWait));
            assert(backupAllCursors());
            fallback = NO;
            changeInterval = YES;
            restoreCursorForIdentifier(savedWait);
            assert(MCBackupExists(savedWait));
            changeInterval = NO;
            restoreCursorForIdentifier(savedWait);
            assert([registry[waitCursor][@"frames"] isEqual:count]);
            assert(!MCBackupExists(savedWait));
        }
        assert(backupAllCursors() && registry[savedWait]);
        restoreCursorForIdentifier(savedWait);
        assert(!MCBackupExists(savedWait));
        failWrite = fallback = YES;
        assert(!backupAllCursors());
        puts("PASS: partial backups, full sheets, failed registration/write and verified restore");
    }
}
