// Spotify's Settings and Vesper's on one page (App/SettingsMerge.m), on a stand-in for Spotify's Settings list as the
// phone's dump shows it: 64pt rows, the last one Logout_SettingsKit's LogoutElement holding a button identified
// SettingsLogoutButton. Vesper's rows stand in as one 1500pt view, taller than the screen, so Spotify's Log out row
// leaves the screen (and the list lets go of its cell) when the page is scrolled to its end.
// Checks: the Spotify title over the first row and the room for it; Vesper's rows where the Log out row is, that row
// hidden; Log out last, under Vesper's; the page scrolls to it; Log out pressed from the end presses Spotify's button
// once and leaves the page where it was; taken apart, the list is Spotify's again; a list whose last row is not Log out
// keeps it and gets Vesper's rows after it; a list laid out over and over in one go, each placement changing what the
// next one is given (as froze the app on the phone as Settings opened), stops being placed after 200 and is placed
// again on the next turn. Logs "settingsmerge checks: n of m right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "App/SettingsMerge.h"

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

static NSUInteger spotifyLogOuts;

@interface MockLogOutTarget : NSObject
@end
@implementation MockLogOutTarget
- (void)logOut { spotifyLogOuts++; }
@end
static MockLogOutTarget *logOutTarget;

// A view class named as Spotify's is: Logout_SettingsKit.LogoutElement's element view.
static Class logOutElementClass(void) {
    static Class cls;
    if (!cls) {
        cls = objc_allocateClassPair(UIView.class, "_TtGC13Element_UIKit11ElementViewVV18Logout_SettingsKit13LogoutElement5PropsP_P__", 0);
        objc_registerClassPair(cls);
    }
    return cls;
}

@interface MockSettingsList : UICollectionView <UICollectionViewDataSource>
@property (nonatomic) BOOL lastIsLogOut;
@property (nonatomic, strong) UIView *vesper;
@property (nonatomic) BOOL merged;
@property (nonatomic) BOOL looping;          // each placement given another height, as a feedback loop does
@property (nonatomic) NSUInteger placements;
@end

@implementation MockSettingsList
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 12; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"row" forIndexPath:path];
    for (UIView *sub in cell.contentView.subviews) [sub removeFromSuperview];
    BOOL logOut = self.lastIsLogOut && path.item == 11;
    if (logOut) {
        UIView *element = [[logOutElementClass() alloc] initWithFrame:cell.contentView.bounds];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.frame = CGRectMake(150, 16, 90, 32);
        [button setTitle:@"Log out" forState:UIControlStateNormal];
        button.accessibilityIdentifier = @"SettingsLogoutButton";
        [button addTarget:logOutTarget action:@selector(logOut) forControlEvents:UIControlEventTouchUpInside];
        [element addSubview:button];
        [cell.contentView addSubview:element];
    } else {
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(48, 20, 300, 24)];
        label.text = [NSString stringWithFormat:@"Spotify row %ld", (long)path.item];
        label.textColor = UIColor.whiteColor;
        [cell.contentView addSubview:label];
    }
    return cell;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.merged) return;
    self.placements++;
    CGFloat height = self.looping ? 1500 + (self.placements % 2) : 1500;
    SGSettingsMergePlace(self, self.vesper, height, [UIFont boldSystemFontOfSize:28]);
}
@end

static MockSettingsList *makeList(CGRect frame, BOOL lastIsLogOut) {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(frame.size.width, 64);
    layout.minimumLineSpacing = 0;
    MockSettingsList *list = [[MockSettingsList alloc] initWithFrame:frame collectionViewLayout:layout];
    list.lastIsLogOut = lastIsLogOut;
    list.dataSource = list;
    list.backgroundColor = UIColor.blackColor;
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentInset = UIEdgeInsetsMake(20, 0, 30, 0);
    [list registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"row"];
    list.vesper = [UIView new];
    list.vesper.backgroundColor = [UIColor colorWithRed:0.1 green:0.15 blue:0.3 alpha:1];
    return list;
}

static void settle(UICollectionView *list) {
    [list setNeedsLayout];
    [list layoutIfNeeded];
    [list setNeedsLayout];
    [list layoutIfNeeded];
}

static void scrollTo(UICollectionView *list, CGFloat y) {
    list.contentOffset = CGPointMake(0, y);
    settle(list);
}

static CGFloat endOffset(UICollectionView *list) {
    return list.contentSize.height + list.contentInset.bottom - list.bounds.size.height;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    logOutTarget = [MockLogOutTarget new];
    dispatch_async(dispatch_get_main_queue(), ^{ [self runIn:root.view]; });
    return YES;
}

- (void)runIn:(UIView *)root {
    MockSettingsList *list = makeList(root.bounds, YES);
    [root addSubview:list];
    settle(list);
    CGFloat baseTop = list.contentInset.top, baseBottom = list.contentInset.bottom;
    CGFloat logOutTop = [list layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:11 inSection:0]].frame.origin.y;
    list.merged = YES;
    scrollTo(list, -list.contentInset.top);

    UILabel *title = SGSettingsMergeHeading(list);
    check([title.text isEqualToString:@"Spotify"] && title.superview == list && CGRectGetMaxY(title.frame) <= 0 &&
          CGRectGetMinY(title.frame) >= -SGSettingsHeadingSpace && title.font.pointSize == 28,
          [NSString stringWithFormat:@"the Spotify title over Spotify's first row: %@ at %@", title.text, NSStringFromCGRect(title.frame)]);
    check(fabs(list.contentInset.top - (baseTop + SGSettingsHeadingSpace)) < 0.5,
          [NSString stringWithFormat:@"room for it at the top: inset %.0f (Spotify's %.0f)", list.contentInset.top, baseTop]);
    check(fabs(list.vesper.frame.origin.y - logOutTop) < 0.5 && list.vesper.frame.size.height == 1500,
          [NSString stringWithFormat:@"Vesper's rows where Spotify's Log out row is (%.0f), before it was seen: %@", logOutTop,
           NSStringFromCGRect(list.vesper.frame)]);

    // Spotify's Log out row on screen: hidden, Vesper's rows over its place.
    scrollTo(list, logOutTop - 200);
    UICollectionViewCell *spotifyRow = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:11 inSection:0]];
    check(spotifyRow && spotifyRow.hidden && [SGSettingsLogOutPath(list) isEqual:[NSIndexPath indexPathForItem:11 inSection:0]],
          [NSString stringWithFormat:@"Spotify's own Log out row hidden once on screen: cell %@ hidden %d", spotifyRow ? @"there" : @"none", spotifyRow.hidden]);

    UIButton *logOut = SGSettingsMergeLogOutButton(list);
    CGRect logOutFrame = [logOut convertRect:logOut.bounds toView:list];
    check([logOut.currentTitle isEqualToString:@"Log out"] && CGRectGetMinY(logOutFrame) >= CGRectGetMaxY(list.vesper.frame),
          [NSString stringWithFormat:@"Log out last, under Vesper's rows (they end at %.0f): %@", CGRectGetMaxY(list.vesper.frame),
           NSStringFromCGRect(logOutFrame)]);

    scrollTo(list, endOffset(list));
    CGRect visible = list.bounds;
    check(CGRectContainsRect(visible, logOutFrame) && fabs(endOffset(list) - (CGRectGetMaxY(logOut.superview.frame) + baseBottom - list.bounds.size.height)) < 1,
          [NSString stringWithFormat:@"the page scrolls to Log out and ends with it: shown %@, button %@", NSStringFromCGRect(visible),
           NSStringFromCGRect(logOutFrame)]);

    BOOL gone = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:11 inSection:0]] == nil;
    CGPoint before = list.contentOffset;
    [logOut sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(spotifyLogOuts == 1 && CGPointEqualToPoint(list.contentOffset, before),
          [NSString stringWithFormat:@"Log out at the end presses Spotify's button once (its row %@): pressed %lu, offset kept %d",
           gone ? @"off screen" : @"on screen", (unsigned long)spotifyLogOuts, CGPointEqualToPoint(list.contentOffset, before)]);

    list.merged = NO;
    SGSettingsMergeRemove(list);
    [list.vesper removeFromSuperview];
    scrollTo(list, logOutTop - 200);
    spotifyRow = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:11 inSection:0]];
    check(!title.superview && !logOut.superview.superview && fabs(list.contentInset.top - baseTop) < 0.5 &&
          fabs(list.contentInset.bottom - baseBottom) < 0.5 && spotifyRow && !spotifyRow.hidden,
          [NSString stringWithFormat:@"taken apart, Spotify's list alone: insets %.0f/%.0f, its Log out row shown %d",
           list.contentInset.top, list.contentInset.bottom, spotifyRow && !spotifyRow.hidden]);
    [list removeFromSuperview];

    // A list whose last row is something else: it stays, and Vesper's rows follow the list.
    MockSettingsList *other = makeList(root.bounds, NO);
    [root addSubview:other];
    settle(other);
    other.merged = YES;
    scrollTo(other, other.contentSize.height - other.bounds.size.height + 100);
    scrollTo(other, other.contentSize.height - other.bounds.size.height + 100);
    UICollectionViewCell *last = [other cellForItemAtIndexPath:[NSIndexPath indexPathForItem:11 inSection:0]];
    check(last && !last.hidden && fabs(other.vesper.frame.origin.y - other.contentSize.height) < 0.5 &&
          !SGSettingsMergeLogOutButton(other).superview.superview,
          [NSString stringWithFormat:@"no Log out row: the last row kept (%@), Vesper's rows after it at %.0f (list ends %.0f), no Log out added",
           last ? (last.hidden ? @"hidden" : @"shown") : @"none", other.vesper.frame.origin.y, other.contentSize.height]);

    [other removeFromSuperview];

    // A loop: laid out 1000 times in one go, each placement given another height. Placing stops after 200, so the
    // loop ends (on the phone it never did, and iOS closed the app); the next turn places the rows once more.
    MockSettingsList *loop = makeList(root.bounds, YES);
    [root addSubview:loop];
    settle(loop);
    loop.merged = YES;
    loop.looping = YES;
    NSUInteger stopsBefore = SGSettingsMergeStops();
    NSUInteger changes = 0;
    CGFloat lastHeight = -1;
    for (int i = 0; i < 1000; i++) {
        [loop setNeedsLayout];
        [loop layoutIfNeeded];
        if (loop.vesper.frame.size.height != lastHeight) changes++;
        lastHeight = loop.vesper.frame.size.height;
    }
    NSUInteger stops = SGSettingsMergeStops() - stopsBefore;
    loop.looping = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [loop layoutIfNeeded];
            check(stops == 1 && changes <= 201 && loop.vesper.frame.size.height == 1500,
                  [NSString stringWithFormat:@"a loop in one go stops being placed: stopped %lu time(s), Vesper's rows resized %lu times in 1000 "
                   @"layouts, placed again after it %.0f tall", (unsigned long)stops, (unsigned long)changes, loop.vesper.frame.size.height]);
            NSLog(@"[harness] settingsmerge checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
                  failures ? @"FAIL" : @"PASS");
        });
    });
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
