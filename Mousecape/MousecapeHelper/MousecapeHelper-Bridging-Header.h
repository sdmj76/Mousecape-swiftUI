//
//  MousecapeHelper-Bridging-Header.h
//  MousecapeHelper
//

#ifndef MousecapeHelper_Bridging_Header_h
#define MousecapeHelper_Bridging_Header_h

#include <stdbool.h>

// Pure C function declarations (no ObjC syntax)
// These functions are defined in HelperBridge.m or linked from mousecloak

#import "../mousecloak/MCLogger.h"

// Session monitoring
#import "../mousecloak/listen.h"

// Cape inspection / apply helpers shared with mousecloak
#import "../mousecloak/apply.h"

// High frame rate cursor capability detection (shared with the main app)
#import "../mousecloak/AdaptiveCursorIPC/AdaptiveCursorIPC.h"

// Cursor management
void ResetCursorsToDefault(void);
bool ApplyCapeAtPath(const char* path);
bool ApplyCapeAtPathReapply(const char* path);

// Preferences (returns C string, caller must not free)
const char* MCPrefsGetLastAppliedCapePath(void);

#endif /* MousecapeHelper_Bridging_Header_h */
