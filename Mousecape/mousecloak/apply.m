//
//  apply.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "create.h"
#import "backup.h"
#import "restore.h"
#import "MCPrefs.h"
#import "NSBitmapImageRep+ColorSpace.h"
#import "MCDefs.h"
#import "AdaptiveCursorIPC/AdaptiveCursorIPC.h"
#import <sys/sysctl.h>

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
        if ([value[MCCursorDictionaryFrameCountKey] unsignedIntegerValue] > systemCursorFrameLimit) {
            return YES;
        }
    }
    return NO;
}

static BOOL MCIsMacBookNeoOnTahoe(void) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26) {
        return NO;
    }

    char model[128] = {0};
    size_t modelSize = sizeof(model);
    return sysctlbyname("hw.model", model, &modelSize, NULL, 0) == 0 &&
           strcmp(model, "Mac17,5") == 0;
}

static NSArray *MCPadCursorImages(NSArray *images, NSUInteger frameCount, CGSize *size) {
    const CGFloat minimumPointSize = 96.0;
    if (size->width <= 0 || size->height <= 0 ||
        (size->width >= minimumPointSize && size->height >= minimumPointSize) ||
        frameCount == 0) {
        return nil;
    }

    CGSize paddedSize = CGSizeMake(MAX(minimumPointSize, size->width),
                                   MAX(minimumPointSize, size->height));
    NSMutableArray *paddedImages = [NSMutableArray arrayWithCapacity:images.count];
    for (id object in images) {
        CGImageRef image = (__bridge CGImageRef)object;
        size_t imageWidth = CGImageGetWidth(image);
        size_t imageHeight = CGImageGetHeight(image);
        if (imageWidth == 0 || imageHeight == 0 || imageHeight % frameCount != 0) {
            return nil;
        }

        size_t frameHeight = imageHeight / frameCount;
        CGFloat scaleX = (CGFloat)imageWidth / size->width;
        CGFloat scaleY = (CGFloat)frameHeight / size->height;
        if (!isfinite(scaleX) || !isfinite(scaleY) || scaleX < 1 || scaleY < 1 ||
            fabs(scaleX - scaleY) > 0.5 || scaleX > 16 || scaleY > 16) {
            return nil;
        }

        size_t paddedWidth = (size_t)ceil(paddedSize.width * scaleX);
        size_t paddedFrameHeight = (size_t)ceil(paddedSize.height * scaleY);
        if (paddedWidth > 8192 || paddedFrameHeight > 8192 / frameCount) {
            return nil;
        }
        size_t paddedHeight = paddedFrameHeight * frameCount;
        CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef bitmap = CGBitmapContextCreate(NULL, paddedWidth, paddedHeight, 8,
                                                     paddedWidth * 4, colorSpace,
                                                     kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(colorSpace);
        if (!bitmap) {
            return nil;
        }

        CGContextClearRect(bitmap, CGRectMake(0, 0, paddedWidth, paddedHeight));
        CGContextSetInterpolationQuality(bitmap, kCGInterpolationNone);
        CGContextDrawImage(bitmap, CGRectMake(0, 0, imageWidth, imageHeight), image);
        CGImageRef padded = CGBitmapContextCreateImage(bitmap);
        CGContextRelease(bitmap);
        if (!padded) {
            return nil;
        }
        [paddedImages addObject:(__bridge_transfer id)padded];
    }

    *size = paddedSize;
    return paddedImages;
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

static BOOL MCRegisterImagesForCursorName(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *name) {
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

    // Validate and clamp hot spot to valid range to prevent CGError=1000
    // The hot spot coordinates must be within cursor dimensions (0 <= hotSpot < MCMaxHotspotValue)
    BOOL clamped = NO;
    if (hotSpot.x < 0) {
        hotSpot.x = 0;
        clamped = YES;
    } else if (hotSpot.x > MCMaxHotspotValue) {
        hotSpot.x = MCMaxHotspotValue;
        clamped = YES;
    }
    if (hotSpot.y < 0) {
        hotSpot.y = 0;
        clamped = YES;
    } else if (hotSpot.y > MCMaxHotspotValue) {
        hotSpot.y = MCMaxHotspotValue;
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

BOOL applyCursorForIdentifier(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *ident, NSUInteger repeatCount) {
    MMLog("=== applyCursorForIdentifier ===");
    MMLog("  Identifier: %s", ident.UTF8String);

    if (frameCount > MCMaxFrameCount || frameCount < 1) {
        MMLog(BOLD RED "Frame count of %s out of range [1...%lu]", ident.UTF8String, (unsigned long)MCMaxFrameCount);
        return NO;
    }

    if (frameCount > systemCursorFrameLimit && !MCIPCSupportsLongAnimations()) {
        MMLog("Full-frame fallback | cursor=%s status=begin reason=%s stored_frames=%lu target_frames=%lu",
              ident.UTF8String, MCIPCRegistrationStatus(NO).UTF8String, (unsigned long)frameCount, (unsigned long)systemCursorFrameLimit);
        NSArray *reducedImages = MCDownsampleImagesForCompatibility(images, frameCount, systemCursorFrameLimit);
        if (!reducedImages) {
            MMLog("Full-frame fallback | cursor=%s status=failed stage=downsample",
                  ident.UTF8String);
            return NO;
        }
        frameDuration *= (CGFloat)frameCount / systemCursorFrameLimit;
        frameCount = systemCursorFrameLimit;
        images = reducedImages;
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
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, name)) {
                anySuccess = YES;
            }
        }
        // Also try the legacy identifier if it wasn't in the discovered set.
        if (![synonyms containsObject:ident]) {
            MMLog("  Trying legacy identifier: %s", ident.UTF8String);
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, ident)) {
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
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, name)) {
                anySuccess = YES;
            }
        }
        if (![synonyms containsObject:ident]) {
            MMLog("  Trying legacy identifier: %s", ident.UTF8String);
            if (MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, ident)) {
                anySuccess = YES;
            }
        }
        CGSSetDockCursorOverride(CGSMainConnectionID(), false);
        MMLog("  IBeam registration result: %s", anySuccess ? "SUCCESS" : "FAILED");
        return anySuccess;
    }

    // Default behavior for all other cursors.
    MMLog("  Using default registration");
    return MCRegisterImagesForCursorName(frameCount, frameDuration, hotSpot, size, images, ident);
}

BOOL applyCapeForIdentifier(NSDictionary *cursor, NSString *identifier, BOOL restore, BOOL animateOnApply) {
    MMLog("=== applyCapeForIdentifier ===");
    MMLog("  Identifier: %s", identifier.UTF8String);
    MMLog("  Restore mode: %s", restore ? "YES" : "NO");
    MMLog("  Animate on apply: %s", animateOnApply ? "YES" : "NO");

    if (!cursor || !identifier) {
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
        NSBitmapImageRep *rep;
        if (type == CGImageGetTypeID()) {
            rep = [[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)object];
        } else {
            rep = [[NSBitmapImageRep alloc] initWithData:object];
        }
        rep = rep.retaggedSRGBSpace;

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
            NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:newRep];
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
            [images addObject:(__bridge id)[newRep CGImage]];
        }
    }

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

    if (!restore && MCIsMacBookNeoOnTahoe()) {
        CGSize paddedSize = size;
        NSArray *paddedImages = MCPadCursorImages(images, applyFrameCount, &paddedSize);
        if (paddedImages) {
            MMLog("Applying MacBook Neo cursor canvas padding (%.1fx%.1f -> %.1fx%.1f points)",
                  size.width, size.height, paddedSize.width, paddedSize.height);
            if (applyCursorForIdentifier(applyFrameCount, frameDuration.doubleValue, hotSpot,
                                         paddedSize, paddedImages, identifier, 0)) {
                return YES;
            }
        }
    }

    return applyCursorForIdentifier(applyFrameCount, frameDuration.doubleValue, hotSpot, size, images, identifier, 0);
}

// Internal implementation with reapply mode support.
// When isReapply is YES, skip resetAllCursors() + backupAllCursors() to avoid
// the visible flash when re-applying the same cape (e.g. Helper startup, session change).
// CGSRegisterCursorWithImages() can directly overwrite already-registered cursors.
static BOOL applyCapeInternal(NSDictionary *dictionary, BOOL isReapply) {
    @autoreleasepool {
        NSDictionary *cursors = dictionary[MCCursorDictionaryCursorsKey];
        NSString *name = dictionary[MCCursorDictionaryCapeNameKey];
        NSNumber *version = dictionary[MCCursorDictionaryCapeVersionKey];
        // Absent key (older cape) → animate (default YES)
        NSNumber *animateNum = dictionary[MCCapeDictionaryAnimateKey];
        BOOL animateOnApply = animateNum ? animateNum.boolValue : YES;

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
            resetAllCursors();
            MMLog("--- Calling backupAllCursors ---");
            backupAllCursors();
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

        for (NSString *key in cursors) {
            NSDictionary *cape = cursors[key];
            MMLog("Hooking for %s", key.UTF8String);

            // Check if cursor has valid image data before attempting to apply
            NSArray *reps = cape[MCCursorDictionaryRepresentationsKey];
            if (!reps || reps.count == 0) {
                MMLog(YELLOW "  Skipping cursor %s - no image data (Representations count: 0)" RESET, key.UTF8String);
                skippedCount++;
                continue;
            }

            BOOL longAnimation = animateOnApply &&
                [cape[MCCursorDictionaryFrameCountKey] unsignedIntegerValue] > systemCursorFrameLimit;
            if (longAnimation && !preparedLongAnimations) {
                MCIPCPrepareForLongAnimations();
                preparedLongAnimations = YES;
            }

            BOOL success = applyCapeForIdentifier(cape, key, NO, animateOnApply);
            if (!success) {
                MMLog(YELLOW "  Failed to apply cursor %s - continuing with remaining cursors..." RESET, key.UTF8String);
                failedCount++;
            } else {
                successCount++;
                if (longAnimation) {
                    if (MCIPCSupportsLongAnimations()) fullFrameCount++;
                    else fallbackCount++;
                }
            }
        }

        MMLog("--- Application Summary ---");
        MMLog("  Total cursors: %lu", (unsigned long)cursors.count);
        MMLog("  Successfully applied: %lu", (unsigned long)successCount);
        MMLog("  Skipped (no images): %lu", (unsigned long)skippedCount);
        MMLog("  Failed: %lu", (unsigned long)failedCount);
        // These counts describe the capability decision made before registration;
        // a later native failure may still have used the compatibility fallback,
        // which is logged per cursor above.
        MMLog("  Long animations (capability): native=%lu fallback=%lu", (unsigned long)fullFrameCount, (unsigned long)fallbackCount);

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
    }
}

BOOL applyCape(NSDictionary *dictionary) {
    return applyCapeInternal(dictionary, NO);
}

BOOL applyCapeReapply(NSDictionary *dictionary) {
    return applyCapeInternal(dictionary, YES);
}

BOOL applyCapeAtPath(NSString *path) {
    MMLog("========================================");
    MMLog("=== applyCapeAtPath ===");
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
        MMLog("Cape file loaded successfully, applying...");
        return applyCape(cape);
    }
    MMLog(BOLD RED "Could not parse valid cape file" RESET);
    return NO;
}

BOOL applyCapeAtPathReapply(NSString *path) {
    MMLog("========================================");
    MMLog("=== applyCapeAtPathReapply ===");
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
        MMLog("Cape file loaded successfully, applying in reapply mode...");
        return applyCapeReapply(cape);
    }
    MMLog(BOLD RED "Could not parse valid cape file" RESET);
    return NO;
}
