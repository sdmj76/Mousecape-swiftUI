//
//  apply.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "apply.h"
#import "create.h"
#import "backup.h"
#import "restore.h"
#import "MCPrefs.h"
#import "NSBitmapImageRep+ColorSpace.h"
#import "MCDefs.h"
#include <math.h>
#import "AdaptiveCursorIPC/AdaptiveCursorIPC.h"

static const NSUInteger systemCursorFrameLimit = 24;

// Returns a compatibility copy of every representation, or nil when any sprite
// sheet cannot be downsampled. Shared by the capability-based fallback and the
// post-registration fallback so both paths preserve the loop duration the same way.
static NSArray * _Nullable MCDownsampleImagesForCompatibility(NSArray *images,
                                                              NSUInteger fromCount,
                                                              NSUInteger toCount) {
    NSMutableArray *reducedImages = [NSMutableArray arrayWithCapacity:images.count];
    NSUInteger index = 0;
    for (id image in images) {
        CGImageRef reduced = MCDownsampleSpriteSheetImage((__bridge CGImageRef)image, fromCount, toCount);
        if (!reduced) {
            MMLog("Compatibility downsample | status=failed rep=%lu from=%lu to=%lu",
                  (unsigned long)index, (unsigned long)fromCount, (unsigned long)toCount);
            return nil;
        }
        [reducedImages addObject:CFBridgingRelease(reduced)];
        index++;
    }
    return reducedImages;
}

BOOL MCCapeContainsLongAnimationAtPath(NSString * _Nullable path) {
    if (!path.length) {
        return NO;
    }

    NSDictionary *cape = [NSDictionary dictionaryWithContentsOfFile:path];
    if (![cape isKindOfClass:NSDictionary.class]) {
        return NO;
    }

    NSDictionary *cursors = cape[MCCursorDictionaryCursorsKey];
    if (![cursors isKindOfClass:NSDictionary.class]) {
        return NO;
    }

    for (id value in cursors.allValues) {
        if (![value isKindOfClass:NSDictionary.class]) {
            continue;
        }
        NSNumber *count = value[MCCursorDictionaryFrameCountKey];
        if ([count isKindOfClass:NSNumber.class] && count.integerValue > (NSInteger)systemCursorFrameLimit) {
            return YES;
        }
    }
    return NO;
}

// Helper function to check if cursor type should be mirrored in left-hand mode
static BOOL shouldMirrorCursorType(NSString *identifier) {
    static NSSet *noMirrorTypes = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        noMirrorTypes = [NSSet setWithArray:@[
            @"com.apple.cursor.29",  // windowNE
            @"com.apple.cursor.33",  // windowNW
            @"com.apple.cursor.35",  // windowSE
            @"com.apple.cursor.37",  // windowSW
            @"com.apple.cursor.30",  // windowNESW
            @"com.apple.cursor.34"   // windowNWSE
        ]];
    });
    return ![noMirrorTypes containsObject:identifier];
}

static BOOL MCRegisterImagesForCursorName(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *name, BOOL *usedFallback) {
    char *cursorName = (char *)name.UTF8String;
    int seed = 0;
    CGSConnectionID cid = CGSMainConnectionID();

    MMLog("--- Registering cursor ---");
    MMLog("  Name: %s", cursorName);
    MMLog("  CGSConnectionID: %d", cid);
    MMLog("  Size: %.1fx%.1f points", size.width, size.height);
    MMLog("  HotSpot: (%.1f, %.1f)", hotSpot.x, hotSpot.y);
    MMLog("  Frames: %lu, Duration: %.4f sec", (unsigned long)frameCount, frameDuration);
    MMLog("  Images array count: %lu", (unsigned long)[images count]);

    if (MCLoggerIsEnabled()) {
        for (NSUInteger i = 0; i < images.count; i++) {
            CGImageRef img = (__bridge CGImageRef)images[i];
            if (img) {
                MMLog("    Image[%lu]: %zux%zu pixels, %zu bpc, %zu bpp",
                      (unsigned long)i,
                      CGImageGetWidth(img),
                      CGImageGetHeight(img),
                      CGImageGetBitsPerComponent(img),
                      CGImageGetBitsPerPixel(img));
            }
        }
    }

    // Validate and clamp hot spot to valid range to prevent CGError=1000.
    // The hot spot must lie within the cursor dimensions. Clamp against the
    // actual size (which grows after shadow compositing) instead of a fixed
    // 32-point value so edge hotspots of large/shadowed cursors are preserved.
    BOOL clamped = NO;
    if (hotSpot.x < 0) {
        hotSpot.x = 0;
        clamped = YES;
    } else if (size.width > 0 && hotSpot.x >= size.width) {
        hotSpot.x = size.width - 1;
        clamped = YES;
    }
    if (hotSpot.y < 0) {
        hotSpot.y = 0;
        clamped = YES;
    } else if (size.height > 0 && hotSpot.y >= size.height) {
        hotSpot.y = size.height - 1;
        clamped = YES;
    }

    if (clamped) {
        MMLog(YELLOW "  Hot spot was out of bounds, clamped to (%.1f, %.1f)" RESET, hotSpot.x, hotSpot.y);
    }

    // The system wrapper rejects >24 frames before sending the data to WindowServer.
    // Preserve the legacy path for short animations; the full-frame path requires successful registration and readback.
    BOOL useNativeIPC = frameCount > systemCursorFrameLimit;
    const char *registrationPath = useNativeIPC ? "native-full-frame" : "CoreGraphics";
    NSTimeInterval startedAt = NSProcessInfo.processInfo.systemUptime;
    MMLog("Cursor registration | status=begin path=%s cursor=%s frames=%lu interval=%.9f",
          registrationPath, cursorName, (unsigned long)frameCount, frameDuration);

    CGError err;
    if (useNativeIPC) {
        err = MCIPCRegister(cid, cursorName, true, true, size, hotSpot,
                                   frameCount, frameDuration, images, &seed);
        if (err != kCGErrorSuccess) {
            // A verified interface can still reject a particular theme (for example
            // WindowServer metadata validation or a concurrent failed recheck).
            // Retry the same cursor with a 24-frame compatibility copy instead of
            // dropping the cursor entirely.
            MMLog("Cursor registration | path=native-full-frame cursor=%s status=failed CGError=%d; retrying compatibility path",
                  cursorName, err);
            NSArray *reducedImages = MCDownsampleImagesForCompatibility(images, frameCount, systemCursorFrameLimit);
            if (reducedImages) {
                CGFloat reducedDuration = frameDuration * (CGFloat)frameCount / systemCursorFrameLimit;
                frameCount = systemCursorFrameLimit;
                frameDuration = reducedDuration;
                images = reducedImages;
                registrationPath = "CoreGraphics-fallback";
                seed = 0;
                err = CGSRegisterCursorWithImages(cid, cursorName, true, true, size, hotSpot,
                                                  frameCount, frameDuration,
                                                  (__bridge CFArrayRef)images, &seed);
            }
        }
    } else {
        err = CGSRegisterCursorWithImages(cid, cursorName, true, true, size, hotSpot,
                                         frameCount, frameDuration,
                                         (__bridge CFArrayRef)images, &seed);
    }

    if (usedFallback && useNativeIPC && frameCount == systemCursorFrameLimit && err == kCGErrorSuccess) {
        *usedFallback = YES;
    }
    MMLog("Cursor registration | path=%s cursor=%s status=%s CGError=%d seed=%d elapsed_ms=%.1f",
          registrationPath, cursorName, err == kCGErrorSuccess ? "success" : "failed", err, seed,
          (NSProcessInfo.processInfo.systemUptime - startedAt) * 1000);
    if (err == kCGErrorSuccess && MCLoggerIsEnabled() &&
        ([name isEqualToString:@"com.apple.coregraphics.Arrow"] || [name isEqualToString:@"com.apple.coregraphics.IBeam"])) {
        CGSize actualSize;
        CGPoint actualHotSpot;
        NSUInteger actualFrames = 0;
        CGFloat actualInterval = 0;
        CFArrayRef actualImages = NULL;
        MMLog("WindowServer readback | cursor=%s status=begin", cursorName);
        CGError readError = CGSCopyRegisteredCursorImages(cid, cursorName, &actualSize, &actualHotSpot,
                                                          &actualFrames, &actualInterval, &actualImages);
        if (readError == kCGErrorSuccess) {
            MMLog("WindowServer readback | cursor=%s status=%s expected_frames=%lu actual_frames=%lu expected_interval=%.9f actual_interval=%.9f",
                  cursorName, actualFrames == frameCount && fabs(actualInterval - frameDuration) < 1e-5 ? "match" : "mismatch",
                  (unsigned long)frameCount, (unsigned long)actualFrames, frameDuration, actualInterval);
        } else {
            MMLog("WindowServer readback | cursor=%s status=failed CGError=%d", cursorName, readError);
        }
        if (actualImages) CFRelease(actualImages);
    }

    return (err == kCGErrorSuccess);
}

static BOOL MCApplyCursor(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *ident, BOOL applyShadow, BOOL *usedFallback) {
    MMLog("=== applyCursorForIdentifier ===");
    MMLog("  Identifier: %s", ident.UTF8String);

    if (frameCount > MCMaxFrameCount || frameCount < 1) {
        MMLog(BOLD RED "Frame count of %s out of range [1...%lu]", ident.UTF8String, (unsigned long)MCMaxFrameCount);
        return NO;
    }

    // A short theme can still restore a long system backup. The Helper may
    // have skipped prewarming in this case. Never run its cold probe in UI code.
    BOOL coldUI = frameCount > systemCursorFrameLimit && NSThread.isMainThread &&
                  NSApp != nil && !MCIPCachedRegistrationStatus();
    if (coldUI) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            MCIPCPrepareForLongAnimations();
        });
    }
    if (frameCount > systemCursorFrameLimit && (coldUI || !MCIPCSupportsLongAnimations())) {
        MMLog("Full-frame fallback | cursor=%s status=begin reason=%s stored_frames=%lu target_frames=%lu",
              ident.UTF8String, coldUI ? "probe-pending" : MCIPCRegistrationStatus(NO).UTF8String,
              (unsigned long)frameCount, (unsigned long)systemCursorFrameLimit);
        NSArray *reducedImages = MCDownsampleImagesForCompatibility(images, frameCount, systemCursorFrameLimit);
        if (!reducedImages) {
            MMLog("Full-frame fallback | cursor=%s status=failed stage=downsample",
                  ident.UTF8String);
            return NO;
        }
        frameDuration *= (CGFloat)frameCount / systemCursorFrameLimit;
        frameCount = systemCursorFrameLimit;
        if (usedFallback) *usedFallback = YES;
        images = reducedImages;
    }

    // Optional drop-shadow compositing (opt-in via MCCursorShadow preference).
    // Runs after frame reduction so the shadow never bakes frames that the
    // registration layer would immediately downsample away. Only theme cursors
    // are shadowed (backups/restores pass applyShadow == NO). On failure the
    // unshadowed images are registered unchanged.
    if (applyShadow) {
        CGSize shadowedSize = size;
        CGPoint shadowedHotSpot = hotSpot;
        NSArray *shadowedImages = MCShadowImagesAndAdjust(images, frameCount, size,
                                                          &shadowedSize, &shadowedHotSpot);
        if (shadowedImages) {
            size = shadowedSize;
            hotSpot = shadowedHotSpot;
            images = shadowedImages;
            MMLog("  Shadow compositing applied for %s (size %.1fx%.1f, hotspot %.1f,%.1f)",
                  ident.UTF8String, size.width, size.height, hotSpot.x, hotSpot.y);
        } else {
            MMLog(YELLOW "  Shadow compositing skipped for %s - registering unshadowed" RESET,
                  ident.UTF8String);
        }
    }

    // Special handling for Arrow on newer macOS where the underlying name may have changed.
    BOOL isArrow = ([ident isEqualToString:@"com.apple.coregraphics.Arrow"] || [ident isEqualToString:@"com.apple.coregraphics.ArrowCtx"]);
    BOOL isIBeam = ([ident isEqualToString:@"com.apple.coregraphics.IBeam"] || [ident isEqualToString:@"com.apple.coregraphics.IBeamXOR"]);

    MMLog("  Is Arrow: %s, Is IBeam: %s", isArrow ? "YES" : "NO", isIBeam ? "YES" : "NO");

    if (isArrow) {
        BOOL anySuccess = NO;
        NSArray *synonyms = MCArrowSynonyms();
        MMLog("  Arrow synonyms to register: %lu", (unsigned long)synonyms.count);
        for (NSString *syn in synonyms) {
            MMLog("    - %s", syn.UTF8String);
        }

        // Register for all discovered Arrow-related names.
        for (NSString *name in synonyms) {
            if (name.length == 0) {
                continue;
            }
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, name, usedFallback)) {
                anySuccess = YES;
            }
        }
        // Also try the legacy identifier if it wasn't in the discovered set.
        if (![synonyms containsObject:ident]) {
            MMLog("  Trying legacy identifier: %s", ident.UTF8String);
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, ident, usedFallback)) {
                anySuccess = YES;
            }
        }

        // Reduce the chance of the Dock overriding the cursor immediately after registration.
        CGSSetDockCursorOverride(CGSMainConnectionID(), false);
        MMLog("  Arrow registration result: %s", anySuccess ? "SUCCESS" : "FAILED");
        return anySuccess;
    }

    // Special handling for I-beam (text cursor) on newer macOS
    if (isIBeam) {
        BOOL anySuccess = NO;
        NSArray *synonyms = MCIBeamSynonyms();
        MMLog("  IBeam synonyms to register: %lu", (unsigned long)synonyms.count);
        for (NSString *syn in synonyms) {
            MMLog("    - %s", syn.UTF8String);
        }

        for (NSString *name in synonyms) {
            if (name.length == 0) {
                continue;
            }
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, name, usedFallback)) {
                anySuccess = YES;
            }
        }
        if (![synonyms containsObject:ident]) {
            MMLog("  Trying legacy identifier: %s", ident.UTF8String);
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, ident, usedFallback)) {
                anySuccess = YES;
            }
        }
        CGSSetDockCursorOverride(CGSMainConnectionID(), false);
        MMLog("  IBeam registration result: %s", anySuccess ? "SUCCESS" : "FAILED");
        return anySuccess;
    }

    // Default behavior for all other cursors.
    MMLog("  Using default registration");
    return MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, ident, usedFallback);
}

BOOL applyCursorForIdentifier(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *ident, NSUInteger repeatCount, BOOL applyShadow) {
    return MCApplyCursor(frameCount, frameDuration, hotSpot, size, images, ident, applyShadow, NULL);
}

// Each representation is a vertical strip of frames at its own pixel density.
static NSArray *imagesByPaddingCursorCanvas(NSArray *images, NSUInteger frameCount,
                                            CGSize size, CGSize paddedSize) {
    if (frameCount < 1 || frameCount > MCMaxFrameCount || images.count == 0 ||
        !isfinite(size.width) || !isfinite(size.height) || size.width <= 0 || size.height <= 0) {
        return nil;
    }

    // Budget all padded RGBA strips together (256 MiB). Preflight every
    // density before allocating bitmaps, including those used only at high zoom.
    size_t remainingPixels = 64 * 1024 * 1024;
    NSMutableArray<NSValue *> *dimensions = [NSMutableArray arrayWithCapacity:images.count];
    for (id representation in images) {
        CGImageRef image = (__bridge CGImageRef)representation;
        size_t width = CGImageGetWidth(image);
        size_t height = CGImageGetHeight(image);
        size_t frameHeight = height / frameCount;
        if (width == 0 || frameHeight == 0 || height % frameCount != 0) {
            return nil;
        }

        double paddedWidth = round(width * (paddedSize.width / size.width));
        double paddedFrameHeight = round(frameHeight * (paddedSize.height / size.height));
        if (!isfinite(paddedWidth) || !isfinite(paddedFrameHeight) ||
            paddedWidth < 1 || paddedFrameHeight < 1 ||
            paddedWidth * paddedFrameHeight * frameCount > remainingPixels) {
            MMLog(YELLOW "  Canvas padding skipped: %.0fx%.0f x %lu frames, %zu pixels remaining" RESET,
                  paddedWidth, paddedFrameHeight, (unsigned long)frameCount, remainingPixels);
            return nil;
        }
        remainingPixels -= (size_t)paddedWidth * (size_t)paddedFrameHeight * frameCount;
        [dimensions addObject:[NSValue valueWithSize:NSMakeSize(paddedWidth, paddedFrameHeight)]];
    }

    NSMutableArray *paddedImages = [NSMutableArray arrayWithCapacity:images.count];
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!colorSpace) {
        return nil;
    }
    for (NSUInteger i = 0; i < images.count; i++) {
        CGImageRef image = (__bridge CGImageRef)images[i];
        size_t width = CGImageGetWidth(image);
        size_t frameHeight = CGImageGetHeight(image) / frameCount;
        NSSize output = dimensions[i].sizeValue;
        size_t outputWidth = (size_t)output.width;
        size_t outputFrameHeight = (size_t)output.height;
        size_t outputHeight = outputFrameHeight * frameCount;
        CGContextRef canvas = CGBitmapContextCreate(NULL, outputWidth, outputHeight, 8, 0,
                                                    colorSpace, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        if (!canvas) {
            break;
        }
        CGContextClearRect(canvas, CGRectMake(0, 0, outputWidth, outputHeight));
        CGContextSetInterpolationQuality(canvas, kCGInterpolationNone);
        BOOL drewAllFrames = YES;
        for (NSUInteger index = 0; index < frameCount; index++) {
            CGImageRef frame = CGImageCreateWithImageInRect(
                image, CGRectMake(0, index * frameHeight, width, frameHeight));
            if (!frame) {
                drewAllFrames = NO;
                break;
            }
            // Anchor each frame to the top left so the existing hotspot stays valid.
            size_t y = outputHeight - index * outputFrameHeight - frameHeight;
            CGContextDrawImage(canvas, CGRectMake(0, y, width, frameHeight), frame);
            CGImageRelease(frame);
        }
        CGImageRef padded = drewAllFrames ? CGBitmapContextCreateImage(canvas) : NULL;
        CGContextRelease(canvas);
        if (!padded) {
            break;
        }
        [paddedImages addObject:(__bridge_transfer id)padded];
    }
    CGColorSpaceRelease(colorSpace);
    return paddedImages.count == images.count ? paddedImages : nil;
}

// Only inspect an encoded image until one usable cursor has been found. In
// particular, never reset a running theme for a draft or a corrupt library file.
static BOOL MCValidCursorFields(NSDictionary *cursor) {
    if (![cursor isKindOfClass:NSDictionary.class] ||
        ![cursor[MCCursorDictionaryRepresentationsKey] isKindOfClass:NSArray.class]) return NO;
    for (NSString *field in @[@"FrameCount", @"FrameDuration", @"PointsWide", @"PointsHigh", @"HotSpotX", @"HotSpotY"]) {
        NSNumber *number = cursor[field];
        if (![number isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)number) == CFBooleanGetTypeID() ||
            !isfinite(number.doubleValue)) return NO;
    }
    double count = [cursor[@"FrameCount"] doubleValue], duration = [cursor[@"FrameDuration"] doubleValue];
    double x = [cursor[@"HotSpotX"] doubleValue], y = [cursor[@"HotSpotY"] doubleValue];
    return count >= 1 && count <= MCMaxFrameCount && trunc(count) == count &&
           duration >= 0 && isfinite(duration * count) &&
           x >= 0 && x < [cursor[@"PointsWide"] doubleValue] && y >= 0 && y < [cursor[@"PointsHigh"] doubleValue];
}

static NSBitmapImageRep *MCApplyBitmap(id object, NSUInteger count) {
    NSBitmapImageRep *rep = nil;
    if (CFGetTypeID((__bridge CFTypeRef)object) == CGImageGetTypeID()) {
        rep = [[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)object];
    } else if ([object isKindOfClass:NSData.class]) {
        rep = [[NSBitmapImageRep alloc] initWithData:object];
    }
    if (!rep || !count || rep.pixelsWide <= 0 || rep.pixelsHigh <= 0 || rep.pixelsHigh % count || !rep.CGImage) return nil;
    return rep;
}

BOOL MCCapeHasApplicableCursor(NSDictionary *cape) {
    if (![cape isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *cursors = cape[MCCursorDictionaryCursorsKey];
    NSString *identifier = cape[MCCursorDictionaryIdentifierKey];
    if (![cursors isKindOfClass:NSDictionary.class] || ![identifier isKindOfClass:NSString.class] || !identifier.length ||
        [identifier hasPrefix:@"."] || [identifier containsString:@".."] ||
        [identifier containsString:@"/"] || [identifier containsString:@"\0"] ||
        ![cape[MCCursorDictionaryCapeNameKey] isKindOfClass:NSString.class] ||
        (cape[@"CapeVersion"] && ![cape[@"CapeVersion"] isKindOfClass:NSNumber.class]) ||
        (cape[@"Animate"] && ![cape[@"Animate"] isKindOfClass:NSNumber.class])) return NO;
    for (id key in cursors) if (![key isKindOfClass:NSString.class]) return NO;
    for (NSString *key in cursors) {
        NSDictionary *cursor = cursors[key];
        if (!key.length || [key containsString:@"\0"] || !MCValidCursorFields(cursor)) continue;
        for (id object in cursor[MCCursorDictionaryRepresentationsKey]) {
            @autoreleasepool {
                if (MCApplyBitmap(object, [cursor[@"FrameCount"] unsignedIntegerValue])) return YES;
            }
        }
    }
    return NO;
}

static BOOL MCApplyCapeEntry(NSDictionary *cursor, NSString *identifier, BOOL restore, BOOL animateOnApply, BOOL *usedFallback) {
    MMLog("=== applyCapeForIdentifier ===");
    MMLog("  Identifier: %s", identifier.UTF8String);
    MMLog("  Restore mode: %s", restore ? "YES" : "NO");
    MMLog("  Animate on apply: %s", animateOnApply ? "YES" : "NO");

    if (!cursor || !identifier || (!restore && !MCValidCursorFields(cursor))) {
        MMLog(BOLD RED "  Invalid cursor or identifier (bad seed)" RESET);
        return NO;
    }

    BOOL lefty = MCFlag(MCPreferencesHandednessKey);
    BOOL pointer = MCCursorIsPointer(identifier);
    NSNumber *frameCount    = cursor[MCCursorDictionaryFrameCountKey];
    NSNumber *frameDuration = cursor[MCCursorDictionaryFrameDuratiomKey];

    MMLog("  Lefty mode: %s", lefty ? "YES" : "NO");
    MMLog("  Is pointer: %s", pointer ? "YES" : "NO");
    MMLog("  FrameCount: %s", frameCount.description.UTF8String);
    MMLog("  FrameDuration: %s", frameDuration.description.UTF8String);
    //    NSNumber *repeatCount   = cursor[MCCursorDictionaryRepeatCountKey];
    
    CGPoint hotSpot         = CGPointMake([cursor[MCCursorDictionaryHotSpotXKey] doubleValue],
                                          [cursor[MCCursorDictionaryHotSpotYKey] doubleValue]);
    CGSize size             = CGSizeMake([cursor[MCCursorDictionaryPointsWideKey] doubleValue],
                                         [cursor[MCCursorDictionaryPointsHighKey] doubleValue]);
    NSArray *reps           = cursor[MCCursorDictionaryRepresentationsKey];
    NSMutableArray *images  = [NSMutableArray array];

    MMLog("  HotSpot: (%.1f, %.1f)", hotSpot.x, hotSpot.y);
    MMLog("  Size: %.1fx%.1f", size.width, size.height);
    MMLog("  Representations count: %lu", (unsigned long)[reps count]);

    BOOL shouldMirror = lefty && !restore && shouldMirrorCursorType(identifier);
    if (shouldMirror) {
        MMLog("Lefty mode for %s", identifier.UTF8String);
        hotSpot.x = size.width - hotSpot.x - 1;
    }

    for (id object in reps) {
        CFTypeID type = CFGetTypeID((__bridge CFTypeRef)object);
        NSBitmapImageRep *rep = MCApplyBitmap(object, frameCount.unsignedIntegerValue);
        if (!rep) continue;
        rep = rep.retaggedSRGBSpace ?: rep;
        if (!rep.CGImage) continue;

        if (!shouldMirror) {
            // special case if array has a type of CGImage already there is no need to convert it
            if (type == CGImageGetTypeID()) {
                [images addObject:object];
                continue;
            }

            [images addObject:(__bridge id)[rep CGImage]];

        } else {
            NSBitmapImageRep *newRep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                               pixelsWide:rep.pixelsWide
                                                                               pixelsHigh:rep.pixelsHigh
                                                                            bitsPerSample:8
                                                                          samplesPerPixel:4
                                                                                 hasAlpha:YES
                                                                                 isPlanar:NO
                                                                           colorSpaceName:NSDeviceRGBColorSpace
                                                                              bytesPerRow:4 * rep.pixelsWide
                                                                             bitsPerPixel:32];
            if (!newRep) continue;
            NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:newRep];
            if (!ctx) continue;
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext:ctx];
            NSAffineTransform *transform = [NSAffineTransform transform];
            [transform translateXBy:rep.pixelsWide yBy:0];
            [transform scaleXBy:-1 yBy:1];
            [transform concat];

            [rep drawInRect:NSMakeRect(0, 0, rep.pixelsWide, rep.pixelsHigh)
                   fromRect:NSZeroRect
                  operation:NSCompositingOperationSourceOver
                   fraction:1.0
             respectFlipped:NO
                      hints:nil];
            [NSGraphicsContext restoreGraphicsState];
            CGImageRef mirrored = newRep.CGImage;
            if (mirrored) [images addObject:(__bridge id)mirrored];
        }
    }

    if (!images.count) return NO;
    // Static mode (Animate=NO): register only the first frame so the applied
    // cursor is static. Crop happens after the mirror loop so the first frame
    // is already mirrored. The full sprite sheet stays in the file untouched.
    NSUInteger applyFrameCount = frameCount.unsignedIntegerValue;
    if (!animateOnApply && applyFrameCount > 1) {
        MMLog("Static mode: registering first frame only (Animate=NO)");
        NSMutableArray *staticImages = [NSMutableArray arrayWithCapacity:images.count];
        for (id image in images) {
            CGImageRef full = (__bridge CGImageRef)image;
            size_t w = CGImageGetWidth(full);
            size_t frameH = CGImageGetHeight(full) / applyFrameCount;
            CGImageRef firstFrame = CGImageCreateWithImageInRect(full, CGRectMake(0, 0, w, frameH));
            if (firstFrame)
                [staticImages addObject:(__bridge_transfer id)firstFrame];  // Create-Rule: array takes ownership
            else
                [staticImages addObject:image];  // Fallback to full image on crop failure
        }
        images = staticImages;
        applyFrameCount = 1;
    }

    // Optional drop-shadow compositing is applied inside applyCursorForIdentifier
    // after frame reduction. Theme cursors (restore == NO) are shadowed when the
    // MCCursorShadow preference is on; backups/restores keep the original glyphs.
    BOOL applyShadow = !restore && MCFlag(MCPreferencesCursorShadowKey);

    // Padding runs before shadow compositing (which happens inside
    // applyCursorForIdentifier), so with both preferences enabled the shadow
    // margins are added on top of the 96-point canvas.
    const CGFloat minimumCanvas = 96.0;
    if (!restore && MCShouldPadCursorCanvas() &&
        (size.width < minimumCanvas || size.height < minimumCanvas)) {
        CGSize paddedSize = CGSizeMake(MAX(size.width, minimumCanvas), MAX(size.height, minimumCanvas));
        NSArray *paddedImages = imagesByPaddingCursorCanvas(images, applyFrameCount, size, paddedSize);
        BOOL paddedFallback = NO;
        if (paddedImages && MCApplyCursor(applyFrameCount, frameDuration.doubleValue,
                                          hotSpot, paddedSize, paddedImages, identifier, applyShadow, &paddedFallback)) {
            if (usedFallback) *usedFallback = paddedFallback;
            return YES;
        }
        MMLog("Cursor canvas padding failed for %s; using the original canvas", identifier.UTF8String);
    }
    return MCApplyCursor(applyFrameCount, frameDuration.doubleValue, hotSpot, size, images, identifier, applyShadow, usedFallback);
}

BOOL applyCapeForIdentifier(NSDictionary *cursor, NSString *identifier, BOOL restore, BOOL animateOnApply) {
    return MCApplyCapeEntry(cursor, identifier, restore, animateOnApply, NULL);
}

// Internal implementation with reapply mode support.
// When isReapply is YES, skip resetAllCursors() + backupAllCursors() to avoid
// the visible flash when re-applying the same cape (e.g. Helper startup, session change).
// CGSRegisterCursorWithImages() can directly overwrite already-registered cursors.
static BOOL applyCapeInternal(NSDictionary *dictionary, BOOL isReapply, MCApplyProgressBlock progress,
                              bool *didReset) {
    if (didReset) *didReset = false;
    @autoreleasepool {
        if (!MCCapeHasApplicableCursor(dictionary)) {
            MMLog("Skipping cape without applicable cursor images");
            return NO;
        }
        // Hide the pointer while (re)registering cursors so the user never sees
        // the intermediate flicker between reset/unregister and re-registration.
        CGSConnectionID cid = CGSMainConnectionID();
        BOOL hidden = CGSHideCursor(cid) == kCGErrorSuccess;
        @try {
        NSDictionary *cursors = dictionary[MCCursorDictionaryCursorsKey];
        NSString *name = dictionary[MCCursorDictionaryCapeNameKey];
        NSNumber *version = dictionary[MCCursorDictionaryCapeVersionKey];
        // Absent key (older cape) → animate (default YES)
        NSNumber *animateNum = dictionary[MCCapeDictionaryAnimateKey];
        BOOL animateOnApply = animateNum == nil || animateNum.boolValue;

        MMLog("========================================");
        MMLog("=== APPLYING CAPE (%s) ===", isReapply ? "REAPPLY" : "FRESH");
        MMLog("========================================");
        MMLog("Cape name: %s", name.UTF8String);
        MMLog("Cape identifier: %s", [dictionary[MCCursorDictionaryIdentifierKey] UTF8String]);
        MMLog("Cape version: %.2f", version.floatValue);
        MMLog("Animate on apply: %s", animateOnApply ? "YES" : "NO");
        MMLog("Total cursors: %lu", (unsigned long)cursors.count);
        MMLog("Cursor identifiers:");
        for (NSString *key in cursors) {
            MMLog("  - %s", key.UTF8String);
        }

        if (!isReapply) {
            MMLog("--- Calling resetAllCursors ---");
            BOOL cleared = MCResetAllCursorsWhileHidden();
            if (didReset) *didReset = cleared;
            MMLog("--- Calling backupAllCursors ---");
            if (!backupAllCursors()) {
                MMLog("Aborting fresh apply because a cursor could not be backed up");
                return NO;
            }
        } else {
            MMLog("--- Skipping reset/backup (reapply mode) ---");
        }

        MMLog("--- Applying cursors ---");

        BOOL preparedLongAnimations = NO;
        NSUInteger successCount = 0;
        NSUInteger fullFrameCount = 0;
        NSUInteger fallbackCount = 0;
        NSUInteger skippedCount = 0;
        NSUInteger failedCount = 0;
        NSUInteger cursorIndex = 0;

        for (NSString *key in cursors) {
            @autoreleasepool {
                NSDictionary *cape = cursors[key];
                MMLog("Hooking for %s", key.UTF8String);

                // Check if cursor has valid image data before attempting to apply
                NSArray *reps = key.length && ![key containsString:@"\0"] && MCValidCursorFields(cape) ? cape[MCCursorDictionaryRepresentationsKey] : nil;
                if (!reps || reps.count == 0) {
                    MMLog(YELLOW "  Skipping cursor %s - no image data (Representations count: 0)" RESET, key.UTF8String);
                    skippedCount++;
                } else {
                    BOOL longAnimation = animateOnApply &&
                        [cape[MCCursorDictionaryFrameCountKey] unsignedIntegerValue] > systemCursorFrameLimit;
                    if (longAnimation && !preparedLongAnimations) {
                        MCIPCPrepareForLongAnimations();
                        preparedLongAnimations = YES;
                    }

                    BOOL usedFallback = NO;
                    BOOL success = MCApplyCapeEntry(cape, key, NO, animateOnApply, &usedFallback);
                    if (!success) {
                        MMLog(YELLOW "  Failed to apply cursor %s - continuing with remaining cursors..." RESET, key.UTF8String);
                        failedCount++;
                    } else {
                        successCount++;
                        if (longAnimation) {
                            if (usedFallback) fallbackCount++;
                            else fullFrameCount++;
                        }
                    }
                }
            }
            cursorIndex++;
            if (progress) progress(cursorIndex, cursors.count, key);
        }

        MMLog("--- Application Summary ---");
        MMLog("  Total cursors: %lu", (unsigned long)cursors.count);
        MMLog("  Successfully applied: %lu", (unsigned long)successCount);
        MMLog("  Skipped (no images): %lu", (unsigned long)skippedCount);
        MMLog("  Failed: %lu", (unsigned long)failedCount);
        // One count per stored cursor. If any registered alias needed fallback, count it once.
        MMLog("  Long animations applied: native=%lu fallback=%lu", (unsigned long)fullFrameCount, (unsigned long)fallbackCount);

        // Consider the cape application successful if at least one cursor was applied
        if (successCount == 0) {
            MMLog(BOLD RED "No cursors were successfully applied!" RESET);
            return NO;
        }

        MCSetDefault(dictionary[MCCursorDictionaryIdentifierKey], MCPreferencesAppliedCursorKey);

        if (skippedCount > 0 || failedCount > 0) {
            MMLog(BOLD GREEN "Applied %s with warnings (success: %lu, skipped: %lu, failed: %lu)" RESET,
                  name.UTF8String, (unsigned long)successCount, (unsigned long)skippedCount, (unsigned long)failedCount);
        } else {
            MMLog(BOLD GREEN "Applied %s successfully! (all %lu cursors)" RESET, name.UTF8String, (unsigned long)successCount);
        }
        MMLog("========================================");

        return YES;
        } @finally {
            if (hidden) CGSShowCursor(cid);
        }
    }
}

BOOL applyCape(NSDictionary *dictionary) {
    return applyCapeInternal(dictionary, NO, nil, NULL);
}

BOOL MCApplyCapeReportingReset(NSDictionary *dictionary, bool *didReset) {
    return applyCapeInternal(dictionary, NO, nil, didReset);
}

BOOL applyCapeReapply(NSDictionary *dictionary) {
    return applyCapeInternal(dictionary, YES, nil, NULL);
}

// Shared path validation + loading; the four public entry points differ only in
// reapply mode and whether a progress block is supplied.
static BOOL applyCapeAtPathInternal(NSString *path, BOOL isReapply, MCApplyProgressBlock progress) {
    MMLog("========================================");
    MMLog("=== applyCapeAtPath%s ===", isReapply ? "Reapply" : "");
    MMLog("========================================");
    MMLog("Input path: %s", path ? path.UTF8String : "(null)");

    // Validate path
    if (!path || path.length == 0) {
        MMLog(BOLD RED "Invalid path" RESET);
        return NO;
    }

    // Resolve symlinks and check for path traversal
    NSString *realPath = [path stringByResolvingSymlinksInPath];
    NSString *standardPath = [realPath stringByStandardizingPath];

    MMLog("Real path: %s", realPath.UTF8String);
    MMLog("Standard path: %s", standardPath.UTF8String);
    MMLog("File exists: %s", [[NSFileManager defaultManager] fileExistsAtPath:standardPath] ? "YES" : "NO");
    MMLog("File readable: %s", [[NSFileManager defaultManager] isReadableFileAtPath:standardPath] ? "YES" : "NO");

    // Validate file extension
    if (![[standardPath pathExtension] isEqualToString:@"cape"]) {
        MMLog(BOLD RED "Invalid file extension - must be .cape" RESET);
        return NO;
    }

    // Check file exists and is readable
    if (![[NSFileManager defaultManager] isReadableFileAtPath:standardPath]) {
        MMLog(BOLD RED "File not readable at path" RESET);
        return NO;
    }

    MMLog("Loading cape file...");
    NSDictionary *cape = [NSDictionary dictionaryWithContentsOfFile:standardPath];
    if (cape) {
        MMLog("Cape file loaded successfully, applying%s...", isReapply ? " in reapply mode" : "");
        return applyCapeInternal(cape, isReapply, progress, NULL);
    }
    MMLog(BOLD RED "Could not parse valid cape file" RESET);
    return NO;
}

BOOL applyCapeAtPath(NSString *path) {
    return applyCapeAtPathInternal(path, NO, nil);
}

BOOL applyCapeAtPathReapply(NSString *path) {
    return applyCapeAtPathInternal(path, YES, nil);
}

BOOL applyCapeAtPathWithProgress(NSString *path, MCApplyProgressBlock progress) {
    return applyCapeAtPathInternal(path, NO, progress);
}

BOOL applyCapeAtPathReapplyWithProgress(NSString *path, MCApplyProgressBlock progress) {
    return applyCapeAtPathInternal(path, YES, progress);
}
