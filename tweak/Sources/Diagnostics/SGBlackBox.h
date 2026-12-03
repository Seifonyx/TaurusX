// The black box: when the app goes away while on screen (a crash, a freeze the system ended, running out of memory),
// the log from just before is kept, and the next launch offers it. The log itself (Core/SGLog.m) already outlives a
// launch; what is added here is knowing that the last session ended badly, why when it can be told, and that
// session's lines on their own.
//
// A small file next to the log says where the session stands: on screen, in the background, or ended cleanly. A
// session that was on screen when the next launch finds it ended unexpectedly; one in the background was ended by
// the system to free memory, which is normal. An Objective-C exception is written into the same file as it happens.
#import <Foundation/Foundation.h>

#define SGKeyBlackBoxOffer @"spotifyglass.diagnostics.offerCloseLog"   // ask after an unexpected close, on until off

// What the last session's file says, put in words; nil when it ended normally (or there was none).
NSString *SGBlackBoxJudge(NSDictionary *marker);
// The lines of `log` written at or after `since` (the log's own "yyyy-MM-dd HH:mm:ss.SSS" stamp), lines without a
// stamp going with the line before them; the last `limit` of them.
NSString *SGBlackBoxTail(NSString *log, NSString *since, NSUInteger limit);
// The stamp the log puts on a line written at `date`.
NSString *SGBlackBoxStamp(NSDate *date);

// From Diagnostics/BlackBoxHook.x's %ctor: judges the last session, keeps its log when it ended badly, and starts
// following this one.
void SGBlackBoxStart(void);
// The last unexpected close's report (its reason, then its log), and when it happened; nil when there was none.
NSString *SGBlackBoxLastReport(void);
NSDate *SGBlackBoxLastDate(void);
// Whether the last close is still to be offered; offering it once marks it.
BOOL SGBlackBoxShouldOffer(void);
void SGBlackBoxMarkOffered(void);
void SGBlackBoxForget(void);
