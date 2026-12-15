//
//  backup.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "backup.h"
#import "apply.h"
#import "listen.h"
#import "AdaptiveCursorIPC/AdaptiveCursorIPC.h"
#import "MCDefs.h"

NSString *backupStringForIdentifier(NSString *identifier) {
    return [NSString stringWithFormat:@"com.sdmj76.mousecape.backup.%@", identifier];
}

NSURL *MCAnimationBackupURL(NSString *backupIdentifier) {
    NSURL *directory = MCSessionBackupDirectory();
    if ([backupIdentifier containsString:@"/"]) return nil;
    return [directory URLByAppendingPathComponent:[backupIdentifier stringByAppendingPathExtension:@"plist"]];
}

BOOL MCBackupExists(NSString *backupIdentifier) {
    bool registered = false;
    MCIsCursorRegistered(CGSMainConnectionID(), (char *)backupIdentifier.UTF8String, &registered);
    return registered || [MCAnimationBackupURL(backupIdentifier) checkResourceIsReachableAndReturnError:nil];
}

// Keep lossless originals independently of the 24-frame registration fallback.
static BOOL MCWriteAnimationBackup(NSDictionary *cape, NSURL *url) {
    if (!url || ![NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
                                      withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    NSMutableDictionary *snapshot = cape.mutableCopy;
    NSMutableArray *sheets = [NSMutableArray array];
    for (id image in cape[MCCursorDictionaryRepresentationsKey]) {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)image];
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        if (!png.length) return NO;
        [sheets addObject:png];
    }
    snapshot[MCCursorDictionaryRepresentationsKey] = sheets;
    return sheets.count && MCWriteBinaryPlist(snapshot, url.path, YES);
}

NSDictionary *MCReadAnimationBackup(NSURL *url) {
    NSDictionary *snapshot = [NSDictionary dictionaryWithContentsOfURL:url];
    NSArray *sheets = snapshot[MCCursorDictionaryRepresentationsKey];
    if (![sheets isKindOfClass:NSArray.class] || !sheets.count) return nil;
    for (NSString *key in @[MCCursorDictionaryFrameCountKey, MCCursorDictionaryFrameDuratiomKey,
                            MCCursorDictionaryPointsWideKey, MCCursorDictionaryPointsHighKey,
                            MCCursorDictionaryHotSpotXKey, MCCursorDictionaryHotSpotYKey]) {
        if (![snapshot[key] isKindOfClass:NSNumber.class]) return nil;
    }
    NSUInteger frames = [snapshot[MCCursorDictionaryFrameCountKey] unsignedIntegerValue];
    if (!frames || frames > MCMaxFrameCount) return nil;
    NSMutableArray *images = [NSMutableArray array];
    for (NSData *png in sheets) {
        if (![png isKindOfClass:NSData.class]) return nil;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithData:png];
        if (!rep.CGImage || rep.pixelsHigh % frames) return nil;
        [images addObject:(__bridge id)rep.CGImage];
    }
    NSMutableDictionary *cape = snapshot.mutableCopy;
    cape[MCCursorDictionaryRepresentationsKey] = images;
    return cape;
}

BOOL backupCursorForIdentifier(NSString *ident) {
    NSString *backupIdent = backupStringForIdentifier(ident);
    if (MCBackupExists(backupIdent)) return YES;

    // Some named cursors are absent on a given OS build.
    NSDictionary *cape = capeWithIdentifier(ident);
    if (!cape) return YES;

    NSUInteger frames = [cape[MCCursorDictionaryFrameCountKey] unsignedIntegerValue];
    if (frames > MCMaxFrameCount) {
        MMLog("Backup exceeds supported frame count: %s (%lu)", ident.UTF8String, (unsigned long)frames);
        return NO;
    }
    // Never accept a compatibility registration as the source of truth.
    // A cold Helper must not trigger a capability probe on the main thread.
    BOOL success = NO;
    if (frames <= 24) {
        success = applyCapeForIdentifier(cape, backupIdent, YES, YES);
    } else if ([MCIPCachedRegistrationStatus() hasPrefix:@"verified-"]) {
        CGSize size = CGSizeMake([cape[MCCursorDictionaryPointsWideKey] doubleValue],
                                 [cape[MCCursorDictionaryPointsHighKey] doubleValue]);
        CGPoint hotspot = CGPointMake([cape[MCCursorDictionaryHotSpotXKey] doubleValue],
                                      [cape[MCCursorDictionaryHotSpotYKey] doubleValue]);
        CGFloat interval = [cape[MCCursorDictionaryFrameDuratiomKey] doubleValue];
        int seed = 0;
        if (MCIPCRegister(CGSMainConnectionID(), backupIdent.UTF8String, true, true, size,
                          hotspot, frames, interval, cape[MCCursorDictionaryRepresentationsKey],
                          &seed) == kCGErrorSuccess) {
            NSDictionary *copy = capeWithIdentifier(backupIdent);
            success = [copy[MCCursorDictionaryFrameCountKey] unsignedIntegerValue] == frames &&
                fabs([copy[MCCursorDictionaryFrameDuratiomKey] doubleValue] - interval) < 1e-6;
            if (!success) {
                CGSRemoveRegisteredCursor(CGSMainConnectionID(), (char *)backupIdent.UTF8String, true);
            }
        }
    }
    if (!success) {
        success = MCWriteAnimationBackup(cape, MCAnimationBackupURL(backupIdent));
    }
    MMLog("Backup %s: %s", ident.UTF8String, success ? "SUCCESS" : "FAILED");
    return success;
}

BOOL backupAllCursors(void) {
    // A failed restore can leave any subset of backups, including Arrow.
    __block BOOL success = YES;
    MCEnumerateAllCursorIdentifiers(^(NSString *name) {
        @autoreleasepool {
            if (!backupCursorForIdentifier(name)) success = NO;
        }
    });
    return success;
}
