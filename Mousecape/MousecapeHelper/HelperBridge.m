//
//  HelperBridge.m
//  MousecapeHelper
//

#import "MousecapeHelper-Bridging-Header.h"
#import "../mousecloak/MCDefs.h"
#import "../mousecloak/MCPrefs.h"
#import <SystemConfiguration/SystemConfiguration.h>

NSString *MCWorkerSelection(void) {
    CFPreferencesSynchronize((__bridge CFStringRef)kMCDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    id value = MCDefault(MCPreferencesAppliedCursorKey);
    return [value isKindOfClass:NSString.class] ? value : nil;
}

void MCWorkerSyncSelection(void) {
    // MCSetDefault notifies as soon as the value is set. A different process
    // can receive that notification before cfprefsd sees the final selection.
    CFPreferencesSynchronize((__bridge CFStringRef)kMCDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.sdmj76.Mousecape.preferencesChanged"), NULL, NULL, true);
}

MCScaleRestoreStatus MCWorkerRestoreCursorScale(NSString *trigger) {
    // A switch can happen while the worker is running or a retry is asleep.
    NSString *user = CFBridgingRelease(SCDynamicStoreCopyConsoleUser(NULL, NULL, NULL));
    if ([user isEqualToString:NSUserName()]) {
        return restoreSavedCursorScale(trigger.UTF8String)
            ? MCScaleRestoreStatusRestored
            : MCScaleRestoreStatusFailed;
    }
    if (user.length && ![user isEqualToString:@"loginwindow"] && ![user isEqualToString:@"(null)"]) {
        MMLog("Session apply | trigger=%s stage=restore-scale status=skipped reason=inactive-user",
              trigger.UTF8String);
        return MCScaleRestoreStatusInactiveUser;
    }
    MMLog("Session apply | trigger=%s stage=restore-scale status=deferred reason=no-active-console-user",
          trigger.UTF8String);
    return MCScaleRestoreStatusFailed;
}

NSString *MCWorkerPrepareIPC(void) {
    // A verified registration function belongs to one process only. Keep the
    // live probe off the main thread even in the short-lived worker.
    __block NSString *status;
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        status = MCIPCRegistrationStatus(NO);
    });
    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
    return status;
}

BOOL MCWorkerApplyCape(NSData *data, BOOL reapply, bool *didReset) {
    *didReset = false;
    // Reuse the exact bytes inspected before the worker received permission
    // to commit. Avoid a second full file read and Swift dictionary bridging.
    NSDictionary *cape = [NSPropertyListSerialization propertyListWithData:data
        options:NSPropertyListImmutable format:NULL error:NULL];
    if (![cape isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *cursors = cape[MCCursorDictionaryCursorsKey];
    NSString *identifier = cape[MCCursorDictionaryIdentifierKey];
    if (![cursors isKindOfClass:NSDictionary.class] || !cursors.count ||
        ![identifier isKindOfClass:NSString.class] || !identifier.length ||
        [identifier containsString:@"/"]) return NO;
    return reapply ? applyCapeReapply(cape) : MCApplyCapeReportingReset(cape, didReset);
}
