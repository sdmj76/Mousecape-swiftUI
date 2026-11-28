#pragma once
#import <Foundation/Foundation.h>

// Synchronous read-only capture. Call on the diagnostic queue.
int MCCaptureCursorIPCReport(NSString * _Nonnull directory);
