//
//  MCDefs.c
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#include "MCDefs.h"
#import "CGSCursor.h"
//NSArray *defaultCursors = nil;

NSString *defaultCursors[] = {
    @"com.apple.coregraphics.Arrow",
    @"com.apple.coregraphics.IBeam",
    @"com.apple.coregraphics.IBeamXOR",
    @"com.apple.coregraphics.Alias",
    @"com.apple.coregraphics.Copy",
    @"com.apple.coregraphics.Move",
    @"com.apple.coregraphics.ArrowCtx",
    @"com.apple.coregraphics.ArrowS",
    @"com.apple.coregraphics.IBeamS",
    @"com.apple.coregraphics.Wait",
    @"com.apple.coregraphics.Empty",
    nil };

NSString *MCErrorDomain = @"com.sdmj76.mousecape.error";

// Hotspot validation constant
const CGFloat   MCMaxHotspotValue                    = 31.99;

// Cursor import limits
// Personal native full-frame adaptation: preserve long source animations.
const NSUInteger MCMaxFrameCount                     = 512;
const NSInteger  MCMaxImportSize                     = 1024;

const CGFloat   MCCursorCreatorVersion               = 2.0;
const CGFloat   MCCursorParserVersion                = 2.0;

const NSString *MCCursorDictionaryMinimumVersionKey  = @"MinimumVersion";
const NSString *MCCursorDictionaryVersionKey         = @"Version";
const NSString *MCCursorDictionaryCursorsKey         = @"Cursors";
const NSString *MCCursorDictionaryAuthorKey          = @"Author";
const NSString *MCCursorDictionaryCloudKey           = @"Cloud";
const NSString *MCCursorDictionaryHiDPIKey           = @"HiDPI";
const NSString *MCCursorDictionaryIdentifierKey      = @"Identifier";
const NSString *MCCursorDictionaryCapeNameKey        = @"CapeName";
const NSString *MCCursorDictionaryCapeVersionKey     = @"CapeVersion";
const NSString *MCCapeDictionaryAnimateKey           = @"Animate";

const NSString *MCCursorDictionaryFrameCountKey      = @"FrameCount";
const NSString *MCCursorDictionaryFrameDuratiomKey   = @"FrameDuration";
const NSString *MCCursorDictionaryBaseFrameDurationKey = @"BaseFrameDuration";
//const NSString *MCCursorDictionaryRepeatCountKey     = @"RepeatCount";
const NSString *MCCursorDictionaryHotSpotXKey        = @"HotSpotX";
const NSString *MCCursorDictionaryHotSpotYKey        = @"HotSpotY";
const NSString *MCCursorDictionaryPointsWideKey      = @"PointsWide";
const NSString *MCCursorDictionaryPointsHighKey      = @"PointsHigh";
const NSString *MCCursorDictionaryRepresentationsKey = @"Representations";

NSString *UUID(void) {
    return [NSUUID UUID].UUIDString;
}

NSString *MMGet(NSString *prompt) {
    MMOut("%s: ", prompt.UTF8String);

    char get[256] = {0};

    fgets(get, sizeof(get), stdin);
    
    // remove newline
    char *pos;
    if ((pos = strchr(get, '\n')) != NULL)
        *pos = '\0';
    
    return @(get);
}

void CGImageWriteToFile(CGImageRef image, CFStringRef path) {
	CFURLRef url = CFURLCreateWithFileSystemPath(NULL, path , kCFURLPOSIXPathStyle, false);
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
	CFRelease(url);
	
    CGImageDestinationAddImage(destination, image, nil);
    
    bool success = CGImageDestinationFinalize(destination);
    if (!success) {
        MMLog("Failed to write image to %s", [(__bridge NSString *)path UTF8String]);
    }
    
    CFRelease(destination);
}

NSData *tiffDataForImage(id image) {
    if ([image isKindOfClass:[NSBitmapImageRep class]]) {
        return [(NSBitmapImageRep *)image TIFFRepresentationUsingCompression:NSTIFFCompressionLZW factor:1.0];
    }
    
    // CGImage
    CGImageRef obj = (__bridge CGImageRef)image;
    CFMutableDataRef mutableData = CFDataCreateMutable(kCFAllocatorDefault, 0);
    CGImageDestinationRef dest = CGImageDestinationCreateWithData(mutableData, CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(dest, obj, NULL);
    CGImageDestinationFinalize(dest);
    
    CFRelease(dest);

    return (__bridge_transfer NSData *)mutableData;
}

BOOL MCWriteBinaryPlist(NSDictionary *plist, NSString *path, BOOL atomically) {
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:&error];
    if (!data) {
        MMLog(BOLD RED "Failed to serialize cape as binary plist" RESET);
        return NO;
    }
    return [data writeToFile:path atomically:atomically];
}

NSDictionary *capeWithIdentifier(NSString *identifier) {

    NSUInteger frameCount;
    CGFloat frameDuration;
    CGPoint hotSpot;
    CGSize size;
    CFArrayRef representations;
    CGError error = 0;

    if (![identifier hasPrefix:@"com.apple.cursor"]) {
        // Named cursor — must be registered to read
        bool registered = false;
        MCIsCursorRegistered(CGSMainConnectionID(), (char *)identifier.UTF8String, &registered);
        if (!registered)
            return nil;
        error = CGSCopyRegisteredCursorImages(CGSMainConnectionID(), (char*)identifier.UTF8String, &size, &hotSpot, &frameCount, &frameDuration, &representations);
    } else {
        // Core cursor — CoreCursorCopyImages can read default images without registration.
        // Sizes include display backing scale but are consistent with the image pixel data,
        // so store them as-is to keep PointsWide/PointsHigh aligned with actual resolution.
        error = CoreCursorCopyImages(CGSMainConnectionID(), [[identifier pathExtension] intValue], &representations, &size, &hotSpot, &frameCount, &frameDuration);
    }
    
    if (error || !representations || !CFArrayGetCount(representations))
        return nil;
    
    NSDictionary *dict = @{MCCursorDictionaryFrameCountKey: @(frameCount), MCCursorDictionaryFrameDuratiomKey: @(frameDuration), MCCursorDictionaryHotSpotXKey: @(hotSpot.x), MCCursorDictionaryHotSpotYKey: @(hotSpot.y), MCCursorDictionaryPointsWideKey: @(size.width), MCCursorDictionaryPointsHighKey: @(size.height), MCCursorDictionaryRepresentationsKey: (__bridge NSArray *)representations};
    
    CFRelease(representations);
    
    return dict;
}

extern NSDictionary *cursorMap(void) {
    static NSDictionary *cursorNameMap = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cursorNameMap = @{
            @"com.apple.cursor.23":             @"Resize N-S",
            @"com.apple.cursor.9":              @"Camera 2",
            @"com.apple.cursor.26":             @"IBeam H.",
            @"com.apple.cursor.29":             @"Window NE",
            @"com.apple.cursor.4":              @"Busy",
            @"com.apple.coregraphics.ArrowCtx": @"Ctx Arrow",
            @"com.apple.cursor.12":             @"Open",
            @"com.apple.cursor.32":             @"Window N-S",
            @"com.apple.cursor.35":             @"Window SE",
            @"com.apple.cursor.15":             @"Counting Down",
            @"com.apple.cursor.38":             @"Window W",
            @"com.apple.cursor.18":             @"Resize E",
            @"com.apple.cursor.41":             @"Cell",
            @"com.apple.cursor.21":             @"Resize N",
            @"com.apple.cursor.5":              @"Copy Drag",
            @"com.apple.cursor.24":             @"Ctx Menu",
            @"com.apple.cursor.27":             @"Window E",
            @"com.apple.cursor.30":             @"Window NE-SW",
            @"com.apple.cursor.10":             @"Camera",
            @"com.apple.cursor.33":             @"Window NW",
            @"com.apple.cursor.13":             @"Pointing",
            @"com.apple.coregraphics.IBeamXOR": @"IBeamXOR",
            @"com.apple.coregraphics.Copy":     @"Copy",
            @"com.apple.coregraphics.Arrow":    @"Arrow",
            @"com.apple.cursor.16":             @"Counting Up/Down",
            @"com.apple.cursor.36":             @"Window S",
            @"com.apple.cursor.39":             @"Resize Square",
            @"com.apple.cursor.19":             @"Resize W-E",
            @"com.apple.cursor.42":             @"Zoom In",
            @"com.apple.cursor.22":             @"Resize S",
            @"com.apple.coregraphics.IBeam":    @"IBeam",
            @"com.apple.coregraphics.Move":     @"Move",
            @"com.apple.cursor.7":              @"Crosshair",
            @"com.apple.cursor.25":             @"Poof",
            @"com.apple.coregraphics.Wait":     @"Wait",
            @"com.apple.cursor.2":              @"Link",
            @"com.apple.cursor.28":             @"Window E-W",
            @"com.apple.cursor.31":             @"Window N",
            @"com.apple.cursor.11":             @"Closed",
            @"com.apple.coregraphics.Alias":    @"Alias",
            @"com.apple.coregraphics.Empty":    @"Empty",
            @"com.apple.cursor.14":             @"Counting Up",
            @"com.apple.cursor.34":             @"Window NW-SE",
            @"com.apple.cursor.8":              @"Crosshair 2",
            @"com.apple.cursor.37":             @"Window SW",
            @"com.apple.cursor.17":             @"Resize W",
            @"com.apple.cursor.40":             @"Help",
            @"com.apple.cursor.3":              @"Forbidden",
            @"com.apple.cursor.20":             @"Cell XOR",
            @"com.apple.cursor.43":             @"Zoom Out",
        };
    });

    return cursorNameMap;
}

NSString *nameForCursorIdentifier(NSString *identifier) {
    NSString *name = cursorMap()[identifier];
    return name ?: @"Unknown";
}

NSArray<NSString *> *MCArrowSynonyms(void) {
    static NSArray<NSString *> *result = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        MMLog("=== Discovering Arrow Synonyms ===");
        NSMutableOrderedSet *set = [[NSMutableOrderedSet alloc] init];
        // Legacy identifiers that worked prior to macOS 26
        [set addObject:@"com.apple.coregraphics.Arrow"];
        [set addObject:@"com.apple.coregraphics.ArrowCtx"];
        MMLog("  Added legacy: com.apple.coregraphics.Arrow");
        MMLog("  Added legacy: com.apple.coregraphics.ArrowCtx");

        // Discover any system-defined cursor names that correspond to Arrow.
        // Historically there are fewer than 64, but use a safe upper bound.
        MMLog("  Scanning system cursors 0-127...");
        int foundCount = 0;
        for (int cursorID = 0; cursorID < 128; cursorID++) {
            char *cname = CGSCursorNameForSystemCursor((CGSCursorID)cursorID);
            if (cname == NULL) {
                continue;
            }
            NSString *name = [NSString stringWithUTF8String:cname];
            if (name.length == 0) {
                continue;
            }
            MMLog("    ID %3d: %s", cursorID, cname);
            foundCount++;
            if ([name rangeOfString:@"arrow" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [set addObject:name];
                MMLog("      ^ Added as Arrow synonym");
            }
        }
        MMLog("  Total system cursors found: %d", foundCount);
        MMLog("  Total Arrow synonyms: %lu", (unsigned long)[set count]);
        result = [set array];
    });
    return result;
}

NSArray<NSString *> *MCIBeamSynonyms(void) {
    static NSArray<NSString *> *result = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        MMLog("=== Discovering IBeam Synonyms ===");
        NSMutableOrderedSet *set = [[NSMutableOrderedSet alloc] init];
        // Legacy identifiers
        [set addObject:@"com.apple.coregraphics.IBeam"];
        [set addObject:@"com.apple.coregraphics.IBeamXOR"];
        MMLog("  Added legacy: com.apple.coregraphics.IBeam");
        MMLog("  Added legacy: com.apple.coregraphics.IBeamXOR");

        // Discover any system-defined cursor names that correspond to I-beam
        MMLog("  Scanning system cursors 0-127...");
        int foundCount = 0;
        for (int cursorID = 0; cursorID < 128; cursorID++) {
            char *cname = CGSCursorNameForSystemCursor((CGSCursorID)cursorID);
            if (cname == NULL) {
                continue;
            }
            NSString *name = [NSString stringWithUTF8String:cname];
            if (name.length == 0) {
                continue;
            }
            foundCount++;
            if ([name rangeOfString:@"ibeam" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [set addObject:name];
                MMLog("    ID %3d: %s ^ Added as IBeam synonym", cursorID, cname);
            }
        }
        MMLog("  Total IBeam synonyms: %lu", (unsigned long)[set count]);
        result = [set array];
    });
    return result;
}

CGError MCIsCursorRegistered(CGSConnectionID cid, char *cursorName, bool *registered) {
//    if (CGSIsCursorRegistered != NULL) {
//        return CGSIsCursorRegistered(cid, cursorName, registered);
//    }
    
    size_t size = 0;
    CGError err = 0;
    err = CGSGetRegisteredCursorDataSize(cid, cursorName, &size);
    
    *registered = !((BOOL)err) && size > 0;
    
    return err;
}

BOOL MCCursorIsPointer(NSString *identifier) {
    static NSArray *pointers = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSDictionary *c = cursorMap();
        pointers = @[ [c allKeysForObject:@"Alias"][0], [c allKeysForObject:@"Arrow"][0], [c allKeysForObject:@"Busy"][0], [c allKeysForObject:@"Closed"][0], [c allKeysForObject:@"Copy Drag"][0], [c allKeysForObject:@"Counting Down"][0], [c allKeysForObject:@"Counting Up"][0], [c allKeysForObject:@"Counting Up/Down"][0], [c allKeysForObject:@"Ctx Menu"][0], [c allKeysForObject:@"Forbidden"][0], [c allKeysForObject:@"Link"][0], [c allKeysForObject:@"Move"][0], [c allKeysForObject:@"Open"][0], [c allKeysForObject:@"Pointing"][0], [c allKeysForObject:@"Poof"][0], [c allKeysForObject:@"Wait"][0], [c allKeysForObject:@"Zoom In"][0], [c allKeysForObject:@"Zoom Out"] ];
    });

    return [pointers containsObject:identifier];
}

void MCEnumerateAllCursorIdentifiers(void (NS_NOESCAPE ^block)(NSString *identifier)) {
    // Enumerate all known cursor identifiers from cursorMap()
    // (includes both com.apple.coregraphics.* and com.apple.cursor.* types)
    NSDictionary *map = cursorMap();
    for (NSString *key in map) {
        block(key);
    }
    // Also enumerate dynamically discovered Arrow and IBeam synonyms
    // (may include names not in cursorMap, e.g., new macOS versions)
    for (NSString *name in MCArrowSynonyms()) {
        block(name);
    }
    for (NSString *name in MCIBeamSynonyms()) {
        block(name);
    }
}

CGImageRef _Nullable MCDownsampleSpriteSheetImage(CGImageRef spriteSheet, NSUInteger fromCount, NSUInteger toCount) {
    size_t width = CGImageGetWidth(spriteSheet);
    size_t totalHeight = CGImageGetHeight(spriteSheet);
    if (toCount < 2 || fromCount < toCount || totalHeight < fromCount || totalHeight % fromCount != 0) return NULL;
    size_t frameHeight = totalHeight / fromCount;
    size_t newTotalHeight = frameHeight * toCount;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!colorSpace) return NULL;
    CGContextRef ctx = CGBitmapContextCreate(NULL, width, newTotalHeight,
                                             8, 0, colorSpace,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colorSpace);
    if (!ctx) return NULL;

    // Uniform sampling: keep first and last frames, evenly sample in between
    double step = (double)(fromCount - 1) / (double)(toCount - 1);

    for (NSUInteger i = 0; i < toCount; i++) {
        NSUInteger sourceIndex = (NSUInteger)round((double)i * step);
        if (sourceIndex > fromCount - 1) sourceIndex = fromCount - 1;

        CGRect cropRect = CGRectMake(0, sourceIndex * frameHeight, width, frameHeight);
        CGImageRef frame = CGImageCreateWithImageInRect(spriteSheet, cropRect);
        if (!frame) {
            CGContextRelease(ctx);
            return NULL;
        }
        CGRect dstRect = CGRectMake(0, (toCount - 1 - i) * frameHeight, width, frameHeight);
        CGContextDrawImage(ctx, dstRect, frame);
        CGImageRelease(frame);
    }

    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

#pragma mark - Cursor shadow compositing (ported from MaCursor MACCursorShadow)

// Shadow parameters in points. Values mirror MACCursorShadow.Parameters.standard.
typedef struct {
    CGFloat offsetX;
    CGFloat offsetY;
    CGFloat blur;
    CGFloat alpha;
    CGFloat supportRadius;
} MCShadowParameters;

// Point-space margins that must be added around a frame to contain the shadow.
typedef struct {
    CGFloat left;
    CGFloat top;
    CGFloat right;
    CGFloat bottom;
} MCShadowMargins;

static MCShadowParameters MCShadowStandardParameters(void) {
    MCShadowParameters p;
    p.offsetX = 2.0;
    p.offsetY = 2.0;
    p.blur = 3.0;
    p.alpha = 0.30;
    p.supportRadius = 8.0;
    return p;
}

static MCShadowMargins MCShadowMarginsForParameters(MCShadowParameters p) {
    MCShadowMargins m;
    m.left   = MAX(0.0, p.supportRadius - p.offsetX);
    m.top    = MAX(0.0, p.supportRadius - p.offsetY);
    m.right  = MAX(0.0, p.supportRadius + p.offsetX);
    m.bottom = MAX(0.0, p.supportRadius + p.offsetY);
    return m;
}

static CGContextRef _Nullable MCShadowCreateContext(NSUInteger width, NSUInteger height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!space) return NULL;
    CGContextRef ctx = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return ctx;
}

// Computes the per-representation shadow layout. Returns NO when the geometry is
// unsupported (the caller then falls back to unshadowed registration).
static BOOL MCShadowLayout(CGImageRef source, NSUInteger frameCount, CGSize pointSize,
                           MCShadowParameters params, MCShadowMargins margins,
                           NSInteger *outScale, NSInteger *outLeft, NSInteger *outTop,
                           NSInteger *outRight, NSInteger *outBottom,
                           NSUInteger *outNewWidth, NSUInteger *outNewFrameHeight,
                           size_t *outWidth, size_t *outFrameHeight) {
    size_t width = CGImageGetWidth(source);
    size_t totalHeight = CGImageGetHeight(source);
    if (width == 0 || totalHeight == 0 || totalHeight % frameCount != 0) return NO;
    size_t frameHeight = totalHeight / frameCount;

    CGFloat rawScale = (CGFloat)width / pointSize.width;
    NSInteger scale = (NSInteger)round(rawScale);
    if (scale < 1 || scale > 16 || fabs((CGFloat)width - pointSize.width * scale) > 0.5 * scale) return NO;

    NSInteger left   = (NSInteger)round(margins.left * scale);
    NSInteger top    = (NSInteger)round(margins.top * scale);
    NSInteger right  = (NSInteger)round(margins.right * scale);
    NSInteger bottom = (NSInteger)round(margins.bottom * scale);

    NSUInteger newWidth = (NSUInteger)((NSInteger)width + left + right);
    NSUInteger newFrameHeight = (NSUInteger)((NSInteger)frameHeight + top + bottom);
    if (newWidth == 0 || newFrameHeight == 0) return NO;

    *outScale = scale; *outLeft = left; *outTop = top; *outRight = right; *outBottom = bottom;
    *outNewWidth = newWidth; *outNewFrameHeight = newFrameHeight;
    *outWidth = width; *outFrameHeight = frameHeight;
    return YES;
}

// Draws one frame into a padded context with the drop shadow baked in. Thread-safe:
// only read-only inputs are shared; the context is created and torn down here.
static CGImageRef _Nullable MCShadowSingleFrame(CGImageRef frame, NSInteger scale,
                                                MCShadowParameters params, CGColorRef shadowColor,
                                                NSInteger left, NSInteger bottom,
                                                NSUInteger newWidth, NSUInteger newFrameHeight) {
    CGContextRef ctx = MCShadowCreateContext(newWidth, newFrameHeight);
    if (!ctx) return NULL;
    CGContextClearRect(ctx, CGRectMake(0, 0, (CGFloat)newWidth, (CGFloat)newFrameHeight));
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    CGContextSetShadowWithColor(ctx, CGSizeMake(params.offsetX * scale, -params.offsetY * scale),
                                params.blur * scale, shadowColor);
    CGContextDrawImage(ctx, CGRectMake((CGFloat)left, (CGFloat)bottom,
                                       (CGFloat)CGImageGetWidth(frame), (CGFloat)CGImageGetHeight(frame)),
                       frame);
    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

NSArray<id> * _Nullable MCShadowImagesAndAdjust(NSArray<id> *images,
                                                NSUInteger frameCount,
                                                CGSize pointSize,
                                                CGSize *outSize,
                                                CGPoint *outHotSpot) {
    if (images.count == 0) return nil;
    if (frameCount < 1 || frameCount > MCMaxFrameCount) return nil;
    if (!isfinite(pointSize.width) || !isfinite(pointSize.height) ||
        pointSize.width <= 0 || pointSize.height <= 0) return nil;

    MCShadowParameters params = MCShadowStandardParameters();
    MCShadowMargins margins = MCShadowMarginsForParameters(params);

    CGColorSpaceRef shadowSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!shadowSpace) return nil;
    CGFloat shadowComponents[4] = {0.0, 0.0, 0.0, params.alpha};
    CGColorRef shadowColor = CGColorCreate(shadowSpace, shadowComponents);
    CGColorSpaceRelease(shadowSpace);
    if (!shadowColor) return nil;

    NSUInteger repCount = images.count;
    NSMutableArray *output = [NSMutableArray arrayWithCapacity:repCount];

    if (frameCount > 1) {
        // Animated: shadow the frames of each representation in parallel across
        // CPU cores, then assemble the bottom-up sheet (same convention as
        // MCDownsampleSpriteSheetImage).
        for (NSUInteger repIdx = 0; repIdx < repCount; repIdx++) {
            CGImageRef source = (__bridge CGImageRef)images[repIdx];
            NSInteger scale, left, top, right, bottom;
            NSUInteger newWidth, newFrameHeight;
            size_t width, frameHeight;
            if (!MCShadowLayout(source, frameCount, pointSize, params, margins,
                                &scale, &left, &top, &right, &bottom,
                                &newWidth, &newFrameHeight, &width, &frameHeight)) {
                CGColorRelease(shadowColor);
                return nil;
            }

            CGImageRef *frames = calloc(frameCount, sizeof(CGImageRef));
            if (!frames) {
                CGColorRelease(shadowColor);
                return nil;
            }

            dispatch_apply(frameCount, DISPATCH_APPLY_AUTO, ^(size_t i) {
                CGRect cropRect = CGRectMake(0, (CGFloat)(i * frameHeight), (CGFloat)width, (CGFloat)frameHeight);
                CGImageRef frame = CGImageCreateWithImageInRect(source, cropRect);
                if (frame) {
                    frames[i] = MCShadowSingleFrame(frame, scale, params, shadowColor,
                                                    left, bottom, newWidth, newFrameHeight);
                    CGImageRelease(frame);
                }
            });

            BOOL ok = YES;
            for (NSUInteger i = 0; i < frameCount; i++) {
                if (!frames[i]) { ok = NO; break; }
            }
            if (!ok) {
                for (NSUInteger i = 0; i < frameCount; i++) {
                    if (frames[i]) CGImageRelease(frames[i]);
                }
                free(frames);
                CGColorRelease(shadowColor);
                return nil;
            }

            CGContextRef sheetCtx = MCShadowCreateContext(newWidth, newFrameHeight * frameCount);
            if (!sheetCtx) {
                for (NSUInteger i = 0; i < frameCount; i++) CGImageRelease(frames[i]);
                free(frames);
                CGColorRelease(shadowColor);
                return nil;
            }
            CGContextClearRect(sheetCtx, CGRectMake(0, 0, (CGFloat)newWidth, (CGFloat)(newFrameHeight * frameCount)));
            CGContextSetInterpolationQuality(sheetCtx, kCGInterpolationNone);
            for (NSUInteger i = 0; i < frameCount; i++) {
                CGContextDrawImage(sheetCtx,
                                   CGRectMake(0, (CGFloat)((frameCount - 1 - i) * newFrameHeight),
                                              (CGFloat)newWidth, (CGFloat)newFrameHeight),
                                   frames[i]);
                CGImageRelease(frames[i]);
            }
            free(frames);

            CGImageRef sheet = CGBitmapContextCreateImage(sheetCtx);
            CGContextRelease(sheetCtx);
            if (!sheet) {
                CGColorRelease(shadowColor);
                return nil;
            }
            [output addObject:(__bridge_transfer id)sheet];
        }
    } else {
        // Static: shadow each representation in parallel.
        CGImageRef *results = calloc(repCount, sizeof(CGImageRef));
        if (!results) {
            CGColorRelease(shadowColor);
            return nil;
        }

        dispatch_apply(repCount, DISPATCH_APPLY_AUTO, ^(size_t repIdx) {
            CGImageRef source = (__bridge CGImageRef)images[repIdx];
            NSInteger scale, left, top, right, bottom;
            NSUInteger newWidth, newFrameHeight;
            size_t width, frameHeight;
            if (MCShadowLayout(source, frameCount, pointSize, params, margins,
                               &scale, &left, &top, &right, &bottom,
                               &newWidth, &newFrameHeight, &width, &frameHeight)) {
                results[repIdx] = MCShadowSingleFrame(source, scale, params, shadowColor,
                                                      left, bottom, newWidth, newFrameHeight);
            }
        });

        for (NSUInteger i = 0; i < repCount; i++) {
            if (!results[i]) {
                for (NSUInteger j = 0; j < repCount; j++) {
                    if (results[j]) CGImageRelease(results[j]);
                }
                free(results);
                CGColorRelease(shadowColor);
                return nil;
            }
            [output addObject:(__bridge_transfer id)results[i]];
        }
        free(results);
    }

    CGColorRelease(shadowColor);

    // Expand registration geometry in points so the hotspot stays on the original
    // glyph. Mousecape never rescales during apply, so the point margins are 1:1.
    if (outSize) {
        outSize->width += (margins.left + margins.right);
        outSize->height += (margins.top + margins.bottom);
    }
    if (outHotSpot) {
        outHotSpot->x += margins.left;
        outHotSpot->y += margins.top;
    }

    return output;
}
