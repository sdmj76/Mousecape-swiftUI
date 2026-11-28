#pragma once
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN
// Each process verifies its own WindowServer connection. Only the result is cached.
// Pass recheck=YES for a user-initiated recheck or a bounded Helper recovery
// probe; it is the only path that bypasses the cached result.
NSString *MCIPCRegistrationStatus(BOOL recheck);
// Returns the cached result without triggering detection, or nil when this process
// has not checked yet. Callers use this to skip detection before starting it.
NSString * _Nullable MCIPCachedRegistrationStatus(void);
// Run the live detection only on first use in this process; afterwards the cached
// result (including a failure) is reused.
void MCIPCPrepareForLongAnimations(void);
BOOL MCIPCSupportsLongAnimations(void);
CGError MCIPCRegister(int connection, const char *name, bool global, bool instantly,
                      CGSize size, CGPoint hotspot, NSUInteger frames, CGFloat interval,
                      NSArray *images, int *seed);
NS_ASSUME_NONNULL_END
