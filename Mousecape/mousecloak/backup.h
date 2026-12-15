//
//  backup.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_backup_h
#define Mousecape_backup_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *backupStringForIdentifier(NSString *identifier);
extern BOOL MCBackupExists(NSString *backupIdentifier);
extern NSURL * _Nullable MCAnimationBackupURL(NSString *backupIdentifier);
extern NSDictionary * _Nullable MCReadAnimationBackup(NSURL *url);
extern BOOL backupCursorForIdentifier(NSString *ident);
extern BOOL backupAllCursors(void);

NS_ASSUME_NONNULL_END

#endif
