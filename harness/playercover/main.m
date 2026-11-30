// Which of the player's cover cells a cover of the mod's goes on (Redesigned/Player/PlayerCoverPick.m). The player's
// covers are a paging UICollectionView, a cell per song of the queue (CoverArtCellImpl, 390x844 at x = 1950000 in the
// screen dump of 30 November), each with its cover view (the tilt view, 342x342) inside. Put on every cell, the playing
// song's cover showed on the songs before and after it while swiping and the covers mixed (1 December). Here a real
// UICollectionView pages through three cells registered under Spotify's cell class name. Checks:
//   1 still on the second song: the second cell's cover view is picked
//   2 paged on to the third: the third's
//   3 while the list is being swiped: nothing picked, and moving said
//   4 the middle cell hidden (Spotify hides the cells out of view): nothing picked, not a neighbour
//   5 a cover view outside the list (the bar's) is never picked
// The log ends with "playercover checks: n of 5 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Redesigned/Player/PlayerCoverPick.h"

static Class sg_cellClass;

// Spotify's list is a UICollectionView subclass of its own (AccessibleCollectionView); this one can say it is dragged.
@interface HarnessList : UICollectionView
@property (nonatomic) BOOL harnessDragging;
@end
@implementation HarnessList
- (BOOL)isDragging {
    return self.harnessDragging || [super isDragging];
}
@end

@interface HarnessDelegate : UIResponder <UIApplicationDelegate, UICollectionViewDataSource>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) HarnessList *list;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    sg_cellClass = objc_allocateClassPair(UICollectionViewCell.class, "_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl", 0);
    objc_registerClassPair(sg_cellClass);
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    UIView *root = self.window.rootViewController.view;
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    layout.minimumLineSpacing = 0;
    layout.minimumInteritemSpacing = 0;
    layout.itemSize = root.bounds.size;
    self.list = [[HarnessList alloc] initWithFrame:root.bounds collectionViewLayout:layout];
    self.list.pagingEnabled = YES;
    self.list.dataSource = self;
    [self.list registerClass:sg_cellClass forCellWithReuseIdentifier:@"cover"];
    [root addSubview:self.list];
    [self performSelector:@selector(check) withObject:nil afterDelay:1.0];
    return YES;
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
    return 3;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"cover" forIndexPath:path];
    UIView *tilt = [cell.contentView viewWithTag:100];
    if (!tilt) {
        tilt = [[UIView alloc] initWithFrame:CGRectMake(24, 103, 342, 342)];
        tilt.tag = 100;
        [cell.contentView addSubview:tilt];
    }
    tilt.accessibilityIdentifier = [NSString stringWithFormat:@"song %ld", (long)path.item];
    return cell;
}

- (NSArray<UIView *> *)tilts {
    NSMutableArray *tilts = [NSMutableArray array];
    for (UICollectionViewCell *cell in self.list.visibleCells) {
        UIView *tilt = [cell.contentView viewWithTag:100];
        if (tilt) [tilts addObject:tilt];
    }
    return tilts;
}

- (void)pageTo:(NSInteger)item {
    self.list.contentOffset = CGPointMake(item * self.list.bounds.size.width, 0);
    [self.list layoutIfNeeded];
}

- (void)check {
    NSUInteger checks = 0, failures = 0;
    BOOL moving = NO;

    [self pageTo:1];
    UIView *picked = SGRPickCoverTilt(self.tilts, sg_cellClass, &moving);
    BOOL right = [picked.accessibilityIdentifier isEqualToString:@"song 1"] && !moving;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 1 still on the second song: %lu cells, picked %@ -- %@", (unsigned long)self.tilts.count,
          picked.accessibilityIdentifier ?: @"none", right ? @"ok" : @"WRONG");

    [self pageTo:2];
    picked = SGRPickCoverTilt(self.tilts, sg_cellClass, &moving);
    right = [picked.accessibilityIdentifier isEqualToString:@"song 2"] && !moving;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 2 paged on to the third: picked %@ -- %@", picked.accessibilityIdentifier ?: @"none", right ? @"ok" : @"WRONG");

    self.list.contentOffset = CGPointMake(1.5 * self.list.bounds.size.width, 0);
    [self.list layoutIfNeeded];
    self.list.harnessDragging = YES;
    picked = SGRPickCoverTilt(self.tilts, sg_cellClass, &moving);
    right = !picked && moving;
    self.list.harnessDragging = NO;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 3 while swiped: picked %@, moving %d -- %@", picked.accessibilityIdentifier ?: @"none", moving,
          right ? @"ok" : @"WRONG");

    [self pageTo:1];
    UICollectionViewCell *middle = [self.list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:1 inSection:0]];
    middle.hidden = YES;
    picked = SGRPickCoverTilt(self.tilts, sg_cellClass, &moving);
    right = !picked && !moving;
    middle.hidden = NO;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 4 middle cell hidden: picked %@ -- %@", picked.accessibilityIdentifier ?: @"none", right ? @"ok" : @"WRONG");

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 342, 342)];
    bar.accessibilityIdentifier = @"bar";
    [self.window.rootViewController.view addSubview:bar];
    NSMutableArray *withBar = [NSMutableArray arrayWithObject:bar];
    [withBar addObjectsFromArray:self.tilts];
    picked = SGRPickCoverTilt(withBar, sg_cellClass, &moving);
    right = [picked.accessibilityIdentifier isEqualToString:@"song 1"];
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 5 a cover view outside the list: picked %@ -- %@", picked.accessibilityIdentifier ?: @"none",
          right ? @"ok" : @"WRONG");

    NSLog(@"[harness] playercover checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
