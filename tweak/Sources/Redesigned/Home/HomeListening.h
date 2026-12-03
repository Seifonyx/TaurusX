// Home's listening card: this week's listening time at the top of Home, against last week by the same day, and a
// bar for each day of the week, today's in Vesper's navy. From Listening stats' own log (Shared/ListeningStats), so
// it is there only while plays are written down, and only once something was played this week. Tapping it opens
// Listening stats.
//
// It sits in the page list's top inset, above Spotify's first section, so Spotify's own sections and their layout
// are untouched (HomeListening.x).
#import <UIKit/UIKit.h>

@class SGPlay;

#define SGRKeyHomeListening @"spotifyglass.redesign.home.listening"   // on unless switched off

typedef struct {
    double minutes[7];     // each day of the week, in the calendar's order from its first weekday
    NSInteger today;       // which of them is today
    int64_t weekMs;        // this week so far
    int64_t lastWeekMs;    // last week up to the same moment
} SGRListeningWeek;

SGRListeningWeek SGRListeningWeekFrom(NSArray<SGPlay *> *plays, NSDate *now, NSCalendar *calendar);
// "4 h 12 min", "38 min", "Under a minute".
NSString *SGRListeningDuration(int64_t ms);
// "18% more than last week", "12% less than last week", "About the same as last week"; nil with nothing last week.
NSString *SGRListeningCompared(int64_t weekMs, int64_t lastWeekMs);

extern const CGFloat SGRListeningCardHeight;

@interface SGRListeningCard : UIView
- (void)showWeek:(SGRListeningWeek)week calendar:(NSCalendar *)calendar;
@property (nonatomic, copy) void (^tapped)(void);
// For the harness.
@property (nonatomic, readonly) UILabel *total, *compared;
@property (nonatomic, readonly) NSArray<UIView *> *bars;
@property (nonatomic, readonly) NSArray<UILabel *> *days;
@end
