//
//  restore.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_restore_h
#define Mousecape_restore_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *restoreStringForIdentifier(NSString *identifier);
extern void restoreCursorForIdentifier(NSString *ident);
extern void resetAllCursors(void);
// Fresh apply owns cursor visibility through reset, backup and re-registration.
// Returns whether this reset cleared the applied selection.
extern BOOL MCResetAllCursorsWhileHidden(void);

NS_ASSUME_NONNULL_END

#endif
