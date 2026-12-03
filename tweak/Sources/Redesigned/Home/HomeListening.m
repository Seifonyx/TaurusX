#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "HomeListening.h"

const CGFloat SGRListeningCardHeight = 176;
static const CGFloat kPadding = 16, kChartHeight = 56, kDayHeight = 16, kBarWidth = 22;

SGRListeningWeek SGRListeningWeekFrom(NSArray<SGPlay *> *plays, NSDate *now, NSCalendar *calendar) {
    SGRListeningWeek week = {{0}, 0, 0, 0};
    NSDate *start = nil;
    NSTimeInterval length = 0;
    if (![calendar rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&start interval:&length forDate:now]) return week;
    NSTimeInterval from = start.timeIntervalSince1970, until = now.timeIntervalSince1970;
    NSTimeInterval lastFrom = from - 7 * 86400, lastUntil = until - 7 * 86400;
    // The day of each play from its own calendar day, so a week across a clock change is still seven days.
    NSInteger firstWeekday = calendar.firstWeekday;
    week.today = ([calendar component:NSCalendarUnitWeekday fromDate:now] - firstWeekday + 7) % 7;
    for (SGPlay *play in plays) {
        NSTimeInterval end = (NSTimeInterval)play.end;
        if (end >= from && end <= until) {
            week.weekMs += play.ms;
            NSInteger day = ([calendar component:NSCalendarUnitWeekday fromDate:[NSDate dateWithTimeIntervalSince1970:end]] - firstWeekday + 7) % 7;
            week.minutes[day] += play.ms / 60000.0;
        } else if (end >= lastFrom && end <= lastUntil) {
            week.lastWeekMs += play.ms;
        }
    }
    return week;
}

NSString *SGRListeningDuration(int64_t ms) {
    int64_t minutes = ms / 60000;
    if (minutes < 1) return @"Under a minute";
    if (minutes < 60) return [NSString stringWithFormat:@"%lld min", minutes];
    return [NSString stringWithFormat:@"%lld h %lld min", minutes / 60, minutes % 60];
}

NSString *SGRListeningCompared(int64_t weekMs, int64_t lastWeekMs) {
    if (lastWeekMs < 60000) return nil;
    double change = (double)(weekMs - lastWeekMs) / lastWeekMs;
    if (fabs(change) < 0.05) return @"About the same as last week";
    long percent = lround(fabs(change) * 100);
    return [NSString stringWithFormat:@"%ld%% %@ than last week by now", percent, change > 0 ? @"more" : @"less"];
}

@implementation SGRListeningCard {
    UILabel *_heading, *_total, *_compared;
    NSArray<UIView *> *_bars;
    NSArray<UILabel *> *_days;
    SGRListeningWeek _week;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = SGRGraphite();
    self.layer.cornerRadius = SGRRadiusCard;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.075].CGColor;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    _heading = [UILabel new];
    _heading.text = @"Listening this week";
    _heading.font = SGRFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryExtraLarge);
    _heading.textColor = SGRSecondary();
    _total = [UILabel new];
    _total.font = SGRMonospacedDigitsFont(SGRDisplayFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryExtraLarge));
    _total.textColor = SGRPrimary();
    _total.adjustsFontSizeToFitWidth = YES;
    _total.minimumScaleFactor = 0.7;
    _compared = [UILabel new];
    _compared.font = SGRFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
    _compared.textColor = SGRTertiary();
    _compared.adjustsFontSizeToFitWidth = YES;
    _compared.minimumScaleFactor = 0.8;
    for (UILabel *label in @[_heading, _total, _compared]) [self addSubview:label];

    NSMutableArray *bars = [NSMutableArray array], *days = [NSMutableArray array];
    for (int i = 0; i < 7; i++) {
        UIView *bar = [UIView new];
        bar.layer.cornerRadius = 4;
        bar.layer.cornerCurve = kCACornerCurveContinuous;
        bar.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        [self addSubview:bar];
        [bars addObject:bar];
        UILabel *day = [UILabel new];
        day.font = SGRFont(UIFontTextStyleCaption2, UIFontWeightMedium, UIContentSizeCategoryLarge);
        day.textAlignment = NSTextAlignmentCenter;
        [self addSubview:day];
        [days addObject:day];
    }
    _bars = bars;
    _days = days;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap)]];
    return self;
}

- (UILabel *)total { return _total; }
- (UILabel *)compared { return _compared; }
- (NSArray<UIView *> *)bars { return _bars; }
- (NSArray<UILabel *> *)days { return _days; }

- (void)tap {
    if (self.tapped) self.tapped();
}

- (void)showWeek:(SGRListeningWeek)week calendar:(NSCalendar *)calendar {
    _week = week;
    _total.text = SGRListeningDuration(week.weekMs);
    _compared.text = SGRListeningCompared(week.weekMs, week.lastWeekMs) ?: @"Your first week counted on this iPhone";
    NSArray<NSString *> *symbols = calendar.veryShortStandaloneWeekdaySymbols;
    for (NSInteger i = 0; i < 7; i++) {
        NSInteger weekday = (calendar.firstWeekday - 1 + i) % 7;
        _days[i].text = weekday < (NSInteger)symbols.count ? symbols[weekday] : @"";
        BOOL today = i == week.today, future = i > week.today;
        _days[i].textColor = today ? SGRPrimary() : SGRTertiary();
        _bars[i].backgroundColor = today ? SGRAccent() : [UIColor colorWithWhite:1 alpha:future ? 0.08 : 0.24];
    }
    self.accessibilityLabel = [NSString stringWithFormat:@"Listening this week, %@. %@", _total.text, _compared.text];
    self.accessibilityHint = @"Opens Listening stats";
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, inner = width - 2 * kPadding;
    _heading.frame = CGRectMake(kPadding, 14, inner, 18);
    _total.frame = CGRectMake(kPadding, 34, inner * 0.55, 30);
    _compared.frame = CGRectMake(kPadding, 64, inner, 16);
    // The tallest bar stops 8 pt under the comparison line (it ends at 80).
    CGFloat baseline = self.bounds.size.height - 12 - kDayHeight - 4;
    double most = 0;
    for (int i = 0; i < 7; i++) most = MAX(most, _week.minutes[i]);
    CGFloat step = inner / 7;
    for (int i = 0; i < 7; i++) {
        CGFloat x = kPadding + step * i + (step - kBarWidth) / 2;
        // A day not reached yet, or one without music, keeps a stub so the week reads as seven days.
        CGFloat height = most > 0 ? MAX(3, round(kChartHeight * _week.minutes[i] / most)) : 3;
        _bars[i].frame = CGRectMake(x, baseline - height, kBarWidth, height);
        _days[i].frame = CGRectMake(kPadding + step * i, baseline + 4, step, kDayHeight);
    }
}

@end
