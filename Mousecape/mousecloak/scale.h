//
//  scale.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/2/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_scale_h
#define Mousecape_scale_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Returns NAN if the session scale cannot be read.
extern float cursorScale(void);
extern float defaultCursorScale(void);
/// Returns YES only when the session reports the requested scale after writing.
extern BOOL setCursorScale(float scale);

NS_ASSUME_NONNULL_END

#endif
