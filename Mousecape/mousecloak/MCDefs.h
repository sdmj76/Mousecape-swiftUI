//
//  MCDefs.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/11/13.
//  Copyright (c) 2013 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_MCDefs_h
#define Mousecape_MCDefs_h

#import <AppKit/AppKit.h>
#import "MCLogger.h"

#define MMOut(format, ...) fprintf(stdout, format, ## __VA_ARGS__)
#define MMLog(format, ...) do { \
    if (MCLoggerShouldLog()) MCLoggerWrite(format, ## __VA_ARGS__); \
} while (0)

#import "CGSCursor.h"
#import "CGSAccessibility.h"

#define RESET   "\033[0m"
#define BLACK   "\033[30m"      /* Black */
#define RED     "\033[31m"      /* Red */
#define GREEN   "\033[32m"      /* Green */
#define YELLOW  "\033[33m"      /* Yellow */
#define BLUE    "\033[34m"      /* Blue */
#define MAGENTA "\033[35m"      /* Magenta */
#define CYAN    "\033[36m"      /* Cyan */
#define WHITE   "\033[37m"      /* White */
#define BOLD    "\033[1m"

NS_ASSUME_NONNULL_BEGIN

extern NSString * _Nullable defaultCursors[];
extern NSString *MCErrorDomain;
extern NSDictionary *cursorNameMap;

typedef NS_ENUM(NSInteger, MCErrorCode) {
    MCErrorInvalidCapeCode = -1,
    MCErrorWriteFailCode   = -2,

    MCErrorInvalidFormatCode = -100,
    MCErrorMultipleCursorIdentifiersCode = -101,

    // Validation errors
    MCErrorFrameCountExceededCode = -200,    // Frame count exceeds the stored animation limit
    MCErrorHotspotOutOfBoundsCode = -201     // Hotspot position out of cursor bounds
};

// Hotspot validation constants
extern const CGFloat   MCMaxHotspotValue;  // Maximum hotspot coordinate value (31.99)

// Cursor import limits
extern const NSUInteger MCMaxFrameCount;   // Maximum stored animation frame count (512; >24 needs the native bridge)
extern const NSInteger  MCMaxImportSize;   // Maximum import image size in pixels (1024)

extern const CGFloat   MCCursorCreatorVersion;
extern const CGFloat   MCCursorParserVersion;
extern const NSString *MCCursorDictionaryMinimumVersionKey;
extern const NSString *MCCursorDictionaryVersionKey;
extern const NSString *MCCursorDictionaryCursorsKey;
extern const NSString *MCCursorDictionaryAuthorKey;
extern const NSString *MCCursorDictionaryCloudKey;
extern const NSString *MCCursorDictionaryHiDPIKey;
extern const NSString *MCCursorDictionaryIdentifierKey;
extern const NSString *MCCursorDictionaryCapeNameKey;
extern const NSString *MCCursorDictionaryCapeVersionKey;
// Optional: whether to apply cursors as animation (YES) or static first frame (NO). Absent = YES.
extern const NSString *MCCapeDictionaryAnimateKey;

// Required cursors for cape format 2.0
extern const NSString *MCCursorDictionaryFrameCountKey;
extern const NSString *MCCursorDictionaryFrameDuratiomKey;
// Optional: import-time frame duration (speed multiplier baseline). Absent = 0 → falls back to current duration.
extern const NSString *MCCursorDictionaryBaseFrameDurationKey;
//extern const NSString *MCCursorDictionaryRepeatCountKey;
extern const NSString *MCCursorDictionaryHotSpotXKey;
extern const NSString *MCCursorDictionaryHotSpotYKey;
extern const NSString *MCCursorDictionaryPointsWideKey;
extern const NSString *MCCursorDictionaryPointsHighKey;
extern const NSString *MCCursorDictionaryRepresentationsKey;

extern NSDictionary *cursorMap(void);
extern NSString *nameForCursorIdentifier(NSString *identifier);

extern NSString *UUID(void);
extern NSDictionary * _Nullable capeWithIdentifier(NSString *identifier);
extern void CGImageWriteToFile(CGImageRef image, CFStringRef path);
extern NSData * _Nullable tiffDataForImage(id image);
extern NSString *MMGet(NSString *prompt);

/// Serialize a property list and write it to disk as a binary plist (.cape file format).
/// Reading remains format-agnostic — both XML and binary plists are supported.
extern BOOL MCWriteBinaryPlist(NSDictionary *plist, NSString *path, BOOL atomically);

extern CGError MCIsCursorRegistered(CGSConnectionID cid, char *cursorName, bool *registered);
extern BOOL MCCursorIsPointer(NSString *identifier);

// Returns all known names the system may use for the Arrow cursor on this OS version
extern NSArray<NSString *> *MCArrowSynonyms(void);
// Returns all known names the system may use for the I-beam (text) cursor on this OS version
extern NSArray<NSString *> *MCIBeamSynonyms(void);

/// Enumerate all cursor identifiers: default cursors + Arrow synonyms + IBeam synonyms
extern void MCEnumerateAllCursorIdentifiers(void (NS_NOESCAPE ^block)(NSString *identifier));

/// Downsample a sprite sheet image from fromCount frames to toCount frames using uniform sampling.
/// Returns a retained image, or NULL on failure.
extern CGImageRef _Nullable MCDownsampleSpriteSheetImage(CGImageRef spriteSheet, NSUInteger fromCount, NSUInteger toCount) CF_RETURNS_RETAINED;

/// Bake a drop shadow into a set of sprite-sheet representations and expand the
/// registration geometry to fit it. Mirrors MACCursorShadow in MaCursor.
/// Returns nil when any representation cannot be processed, in which case the
/// caller must register the original (unshadowed) images unchanged.
extern NSArray<id> * _Nullable MCShadowImagesAndAdjust(NSArray<id> *images,
                                                       NSUInteger frameCount,
                                                       CGSize pointSize,
                                                       CGSize *outSize,
                                                       CGPoint *outHotSpot);

NS_ASSUME_NONNULL_END

#endif
