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

/// Returns the current CGS session scale, or NAN if the read fails.
extern float cursorScale(void);
/// Reads the synchronized Mousecape preference, falling back to 1x.
extern float defaultCursorScale(void);
/// Writes only the CGS session scale and verifies its readback. This does not
/// persist a preference. Even a NO result can mean the scale has changed.
extern BOOL setCursorScale(float scale);

NS_ASSUME_NONNULL_END

#endif
