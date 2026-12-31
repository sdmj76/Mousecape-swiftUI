//
//  MCLogger.h
//  Mousecape
//

#ifndef MCLogger_h
#define MCLogger_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Load the shared setting and observe changes in processes with a run loop.
void MCLoggerStart(void);

/// Preserve the mousecloak CLI's normal console output.
void MCLoggerEnableConsole(void);
/// Keep debug file logging active when the CLI reserves stdout for data.
void MCLoggerDisableConsole(void);

BOOL MCLoggerIsEnabled(void);
BOOL MCLoggerSetEnabled(BOOL enabled);
BOOL MCLoggerShouldLog(void);
NSURL *MCLoggerLogsDirectory(void);

void MCLoggerWrite(const char *format, ...) __attribute__((format(printf, 1, 2)));
void MCLoggerWriteString(const char *message);
void MCLoggerClose(void);

NS_ASSUME_NONNULL_END

#endif /* MCLogger_h */
