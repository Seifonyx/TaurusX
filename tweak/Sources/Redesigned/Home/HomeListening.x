// The listening card's place on Home (HomeListening.h): in the page list's top inset, over Spotify's first section.
// The inset Spotify sets is kept: when it sets one of its own, the card's height is added to that one.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "HomeListening.h"

static char kCardKey, kSetTopKey, kExtraKey;
static const CGFloat kGap = 12;
// The week is added up again at most this often while Home lays out, and whenever Spotify comes back to the front.
// The log can hold years of an imported export, so it is read apart from the main thread, with an SGPlayLog of its
// own; until the first count of a launch is in, the last one kept (for the same week) stands in, so the card does
// not push Home down a moment after it opens.
static const CFTimeInterval kWeekRefresh = 60;
#define SGRKeyHomeListeningKept @"spotifyglass.redesign.home.listening.kept"
static SGRListeningWeek sg_week;
static BOOL sg_haveWeek, sg_counting;
static CFTimeInterval sg_weekAt = -1;
static NSHashTable<UIScrollView *> *sg_lists;

static NSTimeInterval weekStart(NSDate *now) {
    NSDate *start = nil;
    NSTimeInterval length = 0;
    return [NSCalendar.currentCalendar rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&start interval:&length forDate:now]
               ? start.timeIntervalSince1970 : 0;
}

static void keep(SGRListeningWeek week) {
    NSMutableArray *minutes = [NSMutableArray array];
    for (int i = 0; i < 7; i++) [minutes addObject:@(week.minutes[i])];
    [NSUserDefaults.standardUserDefaults setObject:@{@"start": @(weekStart(NSDate.date)), @"minutes": minutes, @"today": @(week.today),
                                                     @"week": @(week.weekMs), @"last": @(week.lastWeekMs)}
                                            forKey:SGRKeyHomeListeningKept];
}

static BOOL kept(SGRListeningWeek *week) {
    NSDictionary *k = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyHomeListeningKept];
    NSArray *minutes = k[@"minutes"];
    if (![minutes isKindOfClass:NSArray.class] || minutes.count != 7 || [k[@"start"] doubleValue] != weekStart(NSDate.date)) return NO;
    for (int i = 0; i < 7; i++) week->minutes[i] = [minutes[i] doubleValue];
    week->today = [k[@"today"] integerValue];
    week->weekMs = [k[@"week"] longLongValue];
    week->lastWeekMs = [k[@"last"] longLongValue];
    return YES;
}

static void countWeek(void) {
    if (sg_counting) return;
    sg_counting = YES;
    sg_weekAt = CACurrentMediaTime();
    NSString *path = SGListeningLogPath();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        SGRListeningWeek week = SGRListeningWeekFrom([[SGPlayLog alloc] initWithPath:path].plays, NSDate.date, NSCalendar.currentCalendar);
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_counting = NO;
            sg_week = week;
            sg_haveWeek = YES;
            keep(week);
            for (UIScrollView *list in sg_lists) [list setNeedsLayout];
        });
    });
}

static SGRListeningWeek currentWeek(void) {
    if (!sg_haveWeek) sg_haveWeek = kept(&sg_week);
    if (sg_weekAt < 0 || CACurrentMediaTime() - sg_weekAt > kWeekRefresh) countWeek();
    return sg_week;
}

static UIViewController *controllerOf(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) return (UIViewController *)r;
    }
    return nil;
}

static void openStats(UIView *from) {
    UIViewController *page = SGListeningStatsPage();
    SGPresentDark(page);
    UINavigationController *navigation = controllerOf(from).navigationController;
    if (navigation) {
        [navigation pushViewController:page animated:YES];
    } else {
        UINavigationController *wrap = [[UINavigationController alloc] initWithRootViewController:page];
        SGPresentDark(wrap);
        [controllerOf(from) presentViewController:wrap animated:YES completion:nil];
    }
}

static void placeCard(UIScrollView *list) {
    if (!sg_lists) sg_lists = [NSHashTable weakObjectsHashTable];
    [sg_lists addObject:list];
    SGRListeningWeek week = currentWeek();
    BOOL wanted = SGFlag(SGRKeyHomeListening, YES) && SGFlag(SGKeyListeningStats, YES) && week.weekMs >= 60000 &&
                  list.bounds.size.width > 200;
    CGFloat extra = wanted ? SGRListeningCardHeight + 2 * kGap : 0;
    CGFloat setTop = [objc_getAssociatedObject(list, &kSetTopKey) doubleValue];
    CGFloat lastExtra = [objc_getAssociatedObject(list, &kExtraKey) doubleValue];
    UIEdgeInsets inset = list.contentInset;
    // Spotify's own inset: ours less what was added, unless Spotify has set one since.
    CGFloat base = objc_getAssociatedObject(list, &kSetTopKey) && fabs(inset.top - setTop) < 0.5 ? setTop - lastExtra : inset.top;
    if (fabs(inset.top - (base + extra)) >= 0.5) {
        BOOL atTop = list.contentOffset.y <= -list.adjustedContentInset.top + 1;
        inset.top = base + extra;
        list.contentInset = inset;
        if (atTop) list.contentOffset = CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top);
    }
    objc_setAssociatedObject(list, &kSetTopKey, @(inset.top), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(list, &kExtraKey, @(extra), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    SGRListeningCard *card = objc_getAssociatedObject(list, &kCardKey);
    if (!wanted) {
        card.hidden = YES;
        return;
    }
    if (!card) {
        card = [SGRListeningCard new];
        __weak UIScrollView *weakList = list;
        card.tapped = ^{ if (weakList) openStats(weakList); };
        objc_setAssociatedObject(list, &kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"redesign home: listening card, %lld min this week", week.weekMs / 60000);
    }
    if (card.superview != list) [list addSubview:card];
    card.hidden = NO;
    [card showWeek:week calendar:NSCalendar.currentCalendar];
    CGRect frame = CGRectMake(SGRSideMargin, -extra + kGap, list.bounds.size.width - 2 * SGRSideMargin, SGRListeningCardHeight);
    if (!CGRectEqualToRect(card.frame, frame)) card.frame = frame;
}

// The page's own list is the one collection view with no other inside which it sits: the shelves are nested in it.
%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    UIScrollView *list = (UIScrollView *)self;
    if (list.bounds.size.height < 300) return;
    for (UIView *v = list.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) return;
    }
    placeCard(list);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillEnterForegroundNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        sg_weekAt = -1;
        for (UIScrollView *list in sg_lists) [list setNeedsLayout];
    }];
}
