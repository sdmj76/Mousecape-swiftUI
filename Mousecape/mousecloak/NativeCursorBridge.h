#import <Cocoa/Cocoa.h>
BOOL NativeCursorSupportsFullFrames(void);
const char *NativeCursorFullFrameStatus(void);
CGError NativeRegisterCursor(int cid, const char *name, bool global, bool instantly,
 CGSize size, CGPoint hotspot, NSUInteger frames, double duration, NSArray *images, int *seed);
