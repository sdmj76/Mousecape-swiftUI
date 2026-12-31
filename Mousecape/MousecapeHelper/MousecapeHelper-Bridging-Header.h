//
//  MousecapeHelper-Bridging-Header.h
//  MousecapeHelper
//

#ifndef MousecapeHelper_Bridging_Header_h
#define MousecapeHelper_Bridging_Header_h

#import "../mousecloak/MCLogger.h"
#import "../mousecloak/listen.h"
#import "../mousecloak/apply.h"
#import "../mousecloak/backup.h"
#import "../mousecloak/restore.h"
#import "../mousecloak/AdaptiveCursorIPC/AdaptiveCursorIPC.h"

NS_ASSUME_NONNULL_BEGIN
NSString * _Nullable MCWorkerSelection(void);
void MCWorkerSyncSelection(void);
NSString *MCWorkerPrepareIPC(void);
BOOL MCWorkerApplyCape(NSData *data, BOOL reapply, bool *didReset);
NS_ASSUME_NONNULL_END

#endif /* MousecapeHelper_Bridging_Header_h */
