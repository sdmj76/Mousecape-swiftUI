//
//  apply.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_apply_h
#define Mousecape_apply_h

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

extern BOOL applyCursorForIdentifier(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *ident, NSUInteger repeatCount, BOOL applyShadow);
extern BOOL applyCapeForIdentifier(NSDictionary *cursor, NSString *identifier, BOOL restore, BOOL animateOnApply);
/// Local validation only, without touching the login session.
extern BOOL MCCapeHasApplicableCursor(NSDictionary *cape);
extern BOOL applyCape(NSDictionary *dictionary);
/// Reports whether fresh apply passed validation and cleared the selection.
extern BOOL MCApplyCapeReportingReset(NSDictionary *dictionary, bool *didReset);
extern BOOL applyCapeAtPath(NSString *path);
// Reapply mode: skip resetAllCursors() + backupAllCursors() to avoid cursor flash.
// Use when re-applying the same cape (Helper startup, session change, display reconfiguration).
extern BOOL applyCapeReapply(NSDictionary *dictionary);
extern BOOL applyCapeAtPathReapply(NSString *path);

/// Progress callback invoked once per cursor style being applied.
/// - Parameters:
///   - completed: number processed, including skipped and failed styles (1...total).
///   - total: total number of cursor styles in the cape.
///   - cursorIdentifier: the macOS cursor identifier for this style, or nil.
typedef void (^MCApplyProgressBlock)(NSUInteger completed, NSUInteger total, NSString * _Nullable cursorIdentifier);

/// Progress-reporting variants of the path-based apply entry points.
/// The legacy functions above are unchanged and simply pass a nil progress block.
extern BOOL applyCapeAtPathWithProgress(NSString *path, MCApplyProgressBlock _Nullable progress);
extern BOOL applyCapeAtPathReapplyWithProgress(NSString *path, MCApplyProgressBlock _Nullable progress);
// Returns YES when the cape at path contains any animation with more than 24
// frames, i.e. when applying it needs the IPC registration capability checked.
extern BOOL MCCapeContainsLongAnimationAtPath(NSString * _Nullable path);

NS_ASSUME_NONNULL_END

#endif
