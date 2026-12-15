//
//  MCPrefs.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "MCPrefs.h"
#import "MCDefs.h"
#import <sys/sysctl.h>

NSString *MCPreferencesAppliedCursorKey          = @"MCAppliedCursor";
NSString *MCPreferencesCursorScaleKey            = @"MCCursorScale";
NSString *MCPreferencesHandednessKey             = @"MCHandedness";
NSString *MCPreferencesCursorShadowKey           = @"MCCursorShadow";
NSString *MCPreferencesPadCursorCanvasKey       = @"MCPadCursorCanvas";
NSString *MCPreferencesLastStartupSessionKey     = @"MCLastStartupSession";

id MCDefaultFor(NSString *key, NSString *user, NSString *host) {
    NSString *value = (__bridge_transfer NSString *)CFPreferencesCopyValue((__bridge CFStringRef)key, (__bridge CFStringRef)kMCDomain, (__bridge CFStringRef)user, (__bridge CFStringRef)host);
#ifdef DEBUG
    MMLog("MCDefaultFor: key=%s, user=%s, value=%s",
          key.UTF8String,
          user.UTF8String,
          value ? [value description].UTF8String : "(null)");
#endif
    return value;
}

id MCDefault(NSString *key) {
    id value = (__bridge_transfer id)CFPreferencesCopyValue(
        (__bridge CFStringRef)key,
        (__bridge CFStringRef)kMCDomain,
        kCFPreferencesCurrentUser,
        kCFPreferencesAnyHost
    );
#ifdef DEBUG
    MMLog("MCDefault: key=%s, value=%s",
          key.UTF8String,
          value ? [value description].UTF8String : "(null)");
#endif
    return value;
}

BOOL MCShouldPadCursorCanvas(void) {
    NSNumber *override = MCDefault(MCPreferencesPadCursorCanvasKey);
    if (override != nil) {
        return override.boolValue;
    }

    static dispatch_once_t onceToken;
    static BOOL modelDefault = NO;
    dispatch_once(&onceToken, ^{
        char model[128] = {0};
        size_t size = sizeof(model) - 1;
        if (sysctlbyname("hw.model", model, &size, NULL, 0) == 0) {
            NSArray<NSString *> *neoModels = @[@"Mac17,5"];
            modelDefault = [neoModels containsObject:[NSString stringWithUTF8String:model]];
        }
    });
    return modelDefault;
}

void MCSetDefaultFor(id value, NSString *key, NSString *user, NSString *host) {
#ifdef DEBUG
    MMLog("MCSetDefaultFor: key=%s, user=%s, value=%s",
          key.UTF8String,
          user.UTF8String,
          value ? [value description].UTF8String : "(null)");
#endif
    CFPreferencesSetValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kMCDomain, (__bridge CFStringRef)user, (__bridge CFStringRef)host);
    //    CFPreferencesSynchronize((CFStringRef)kMCDomain, (CFStringRef)user, (CFStringRef)host);

    // Post Darwin notification to notify Helper about preference change
    if ([key isEqualToString:MCPreferencesAppliedCursorKey]) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFSTR("com.sdmj76.Mousecape.preferencesChanged"),
            NULL,
            NULL,
            true
        );
#ifdef DEBUG
        MMLog("Posted Darwin notification: com.sdmj76.Mousecape.preferencesChanged");
#endif
    }
}

