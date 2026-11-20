#pragma once
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN
// Each process verifies its own WindowServer connection. Only the result is cached.
NSString *MCIPCRegistrationStatus(BOOL recheck);
// Once per animated cape, retry a previous failure and reuse a verified registration.
void MCIPCPrepareForLongAnimations(void);
BOOL MCIPCSupportsLongAnimations(void);
CGError MCIPCRegister(int connection, const char *name, bool global, bool instantly,
                      CGSize size, CGPoint hotspot, NSUInteger frames, CGFloat interval,
                      NSArray *images, int *seed);
NS_ASSUME_NONNULL_END
