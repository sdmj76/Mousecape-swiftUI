#import <Cocoa/Cocoa.h>
BOOL NativeCursorSupportsFullFrames(void);
const char *NativeCursorFullFrameStatus(void);
/// Exact loaded-image extent of a function, from Mach-O LC_FUNCTION_STARTS when
/// available. Diagnostics use this instead of compact-unwind bounds, which can
/// span several adjacent functions on macOS 15.
BOOL NativeCursorFunctionLength(const void *function, size_t *length);
BOOL NativeCursorFunctionBounds(const void *function, size_t *length, BOOL *tableAbsent);
CGError NativeRegisterCursor(int cid, const char *name, bool global, bool instantly,
 CGSize size, CGPoint hotspot, NSUInteger frames, double duration, NSArray *images, int *seed);
