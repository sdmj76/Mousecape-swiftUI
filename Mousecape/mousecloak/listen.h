//
//  listen.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_listen_h
#define Mousecape_listen_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSURL * _Nullable MCSessionBackupDirectory(void);
extern NSString * _Nullable appliedCapePathForUser(NSString *user);
extern void listener(void);
extern const char *startSessionMonitor(void);

/// The login item handles startup separately and queues replays in workers.
/// With a handler installed the queue also owns restoring the saved scale.
/// Only a console switch supplies a username and requires a backup check.
typedef void (^MCSessionReplayHandler)(NSString *trigger, NSString * _Nullable consoleUser);
extern const char *startSessionMonitorWithReplay(MCSessionReplayHandler _Nullable replay);
extern BOOL restoreSavedCursorScale(const char *trigger);
extern NSString * _Nullable MCExplicitResetToken(void);
extern BOOL MCLoginSessionNeedsSetup(void);
extern void MCMarkLoginSessionHandled(void);
extern BOOL MCSystemBackupExists(void);

NS_ASSUME_NONNULL_END

#endif
