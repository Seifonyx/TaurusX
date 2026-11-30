// What the app-wide hooks cost a frame. They run on every layout of every view (SGRPlainCheck.x), every label's
// text and place (PlayerHeader.x), every collection view's layout and cell sizing (DrawerAddAccount.x) and every
// notification posted (WedgeForensics.x), so a slow one costs on every scrolled frame everywhere.
//
// A screen like a busy Spotify page -- a list of 60 rows, each a picture, three labels, two buttons and nested
// views, about 1,500 views in all, plus a collection view of small cells -- is changed and laid out again 400 times:
// new texts, new widths, a scroll of the collection view, 40 notifications. Each pass is timed. A frame at 120 Hz is
// 8.3 ms and the hooks must leave Spotify nearly all of it, so the pass must average under kAverageBudget ms and its
// slowest (after warm-up) stay under kWorstBudget ms. The log ends with "perf checks: n of 2 right -- PASS" or FAIL.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

static const double kAverageBudget = 4.0, kWorstBudget = 16.0;
static const NSUInteger kRows = 60, kPasses = 400;

@interface HarnessDelegate : UIResponder <UIApplicationDelegate, UICollectionViewDataSource>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    UIScrollView *_page;
    NSMutableArray<UILabel *> *_labels;
    UICollectionView *_grid;
}

static UIView *nest(UIView *parent, NSUInteger depth) {
    UIView *view = parent;
    for (NSUInteger i = 0; i < depth; i++) {
        UIView *inner = [[UIView alloc] initWithFrame:CGRectInset(view.bounds, 1, 1)];
        inner.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [view addSubview:inner];
        view = inner;
    }
    return view;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    CGFloat W = root.view.bounds.size.width, H = root.view.bounds.size.height;
    _labels = [NSMutableArray array];

    _page = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, W, H / 2)];
    _page.contentSize = CGSizeMake(W, kRows * 64);
    [root.view addSubview:_page];
    for (NSUInteger r = 0; r < kRows; r++) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, r * 64, W, 64)];
        row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [_page addSubview:row];
        UIView *body = nest(row, 6);
        UIImageView *art = [[UIImageView alloc] initWithFrame:CGRectMake(8, 8, 48, 48)];
        art.image = [UIImage systemImageNamed:@"music.note"];
        [nest(body, 3) addSubview:art];
        for (NSUInteger l = 0; l < 3; l++) {
            UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(64, 4 + l * 18, W - 160, 18)];
            label.textColor = UIColor.whiteColor;
            label.text = [NSString stringWithFormat:@"Row %lu line %lu", (unsigned long)r, (unsigned long)l];
            [nest(body, 2) addSubview:label];
            [_labels addObject:label];
        }
        for (NSUInteger b = 0; b < 2; b++) {
            UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
            button.frame = CGRectMake(W - 88 + b * 40, 12, 40, 40);
            [button setImage:[UIImage systemImageNamed:b ? @"ellipsis" : @"plus.circle"] forState:UIControlStateNormal];
            [nest(body, 2) addSubview:button];
        }
    }

    UICollectionViewFlowLayout *flow = [UICollectionViewFlowLayout new];
    flow.itemSize = CGSizeMake(floor(W / 4) - 2, 80);
    _grid = [[UICollectionView alloc] initWithFrame:CGRectMake(0, H / 2, W, H / 2) collectionViewLayout:flow];
    [_grid registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"cell"];
    _grid.dataSource = self;
    [root.view addSubview:_grid];
    [self.window makeKeyAndVisible];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSUInteger views = 0;
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root.view];
        while (queue.count) {
            UIView *v = queue.lastObject;
            [queue removeLastObject];
            views++;
            [queue addObjectsFromArray:v.subviews];
        }
        NSLog(@"[harness] perf: %lu views on screen", (unsigned long)views);
        [self run];
    });
    return YES;
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 400; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:path];
    UILabel *label = (UILabel *)[cell.contentView viewWithTag:7];
    if (!label) {
        label = [[UILabel alloc] initWithFrame:cell.contentView.bounds];
        label.tag = 7;
        label.textColor = UIColor.whiteColor;
        [cell.contentView addSubview:label];
    }
    label.text = [NSString stringWithFormat:@"%ld", (long)path.item];
    return cell;
}

- (void)run {
    NSMutableArray<NSNumber *> *times = [NSMutableArray arrayWithCapacity:kPasses];
    UIView *root = self.window.rootViewController.view;
    for (NSUInteger pass = 0; pass < kPasses; pass++) {
        CFTimeInterval start = CACurrentMediaTime();
        @autoreleasepool {
            for (NSUInteger i = pass % 3; i < _labels.count; i += 3) {
                UILabel *label = _labels[i];
                label.text = [NSString stringWithFormat:@"Pass %lu %lu", (unsigned long)pass, (unsigned long)i];
                CGRect frame = label.frame;
                frame.size.width = 120 + (pass * 7 + i) % 80;
                label.frame = frame;
            }
            _page.frame = CGRectMake(0, 0, root.bounds.size.width - (pass % 2), _page.bounds.size.height);
            for (UIView *row in _page.subviews) [row setNeedsLayout];
            _grid.contentOffset = CGPointMake(0, (pass * 37) % 2400);
            for (NSUInteger n = 0; n < 40; n++)
                [NSNotificationCenter.defaultCenter postNotificationName:@"pw.taurus.perfharness.tick" object:nil userInfo:nil];
            [root setNeedsLayout];
            [root layoutIfNeeded];
            [_grid layoutIfNeeded];
            for (UIView *row in _page.subviews) [row layoutIfNeeded];
        }
        [times addObject:@((CACurrentMediaTime() - start) * 1000)];
    }
    NSArray<NSNumber *> *sorted = [times sortedArrayUsingSelector:@selector(compare:)];
    double sum = 0;
    for (NSNumber *t in times) sum += t.doubleValue;
    double average = sum / times.count, p95 = sorted[(NSUInteger)(sorted.count * 0.95)].doubleValue;
    // The first passes warm caches (class answers, glyphs); the worst is taken after them.
    double steadyWorst = 0, first = times.firstObject.doubleValue;
    for (NSUInteger i = 20; i < times.count; i++) steadyWorst = MAX(steadyWorst, times[i].doubleValue);
    BOOL averageOK = average < kAverageBudget, worstOK = steadyWorst < kWorstBudget;
    NSLog(@"[harness] check 1 average pass: %.2f ms (p95 %.2f, budget %.1f) -- %@", average, p95, kAverageBudget, averageOK ? @"ok" : @"TOO SLOW");
    NSLog(@"[harness] check 2 slowest pass after warm-up: %.2f ms (first %.2f, budget %.1f) -- %@", steadyWorst, first, kWorstBudget,
          worstOK ? @"ok" : @"TOO SLOW");
    NSUInteger right = (averageOK ? 1 : 0) + (worstOK ? 1 : 0);
    NSLog(@"[harness] perf checks: %lu of 2 right -- %@", (unsigned long)right, right == 2 ? @"PASS" : @"FAIL");
}
@end

// Before every %ctor, so the redesign's hooks install.
__attribute__((constructor(101))) static void harnessDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
