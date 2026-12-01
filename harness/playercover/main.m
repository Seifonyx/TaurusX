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
//   6 stopped part way between two cells without a finger (Spotify's own scroll for the skip button): not at rest
//   7 each cell's song counted from the one at rest: mid-swipe the cell sliding in is the next song of the queue, the
//     one before is the song before, and a cell past the queue's end is none
//   8 the songs of the cells as the phone has them (numbered from 5000, no songs before the playing one in the queue):
//     after a quick swipe three cells on, the cells before keep their songs, so a swipe back shows their covers on the
//     way; another queue (cell 5000 another song) forgets the old
//   9 12 songs skipped on and back: Death Metal's cell is still known (every cell kept; the old limit of 8 lost it)
// The log ends with "playercover checks: n of 9 right -- PASS".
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

    [bar removeFromSuperview];

    // 6
    self.list.contentOffset = CGPointMake(1.5 * self.list.bounds.size.width, 0);
    [self.list layoutIfNeeded];
    picked = SGRPickCoverTilt(self.tilts, sg_cellClass, &moving);
    right = !picked && moving;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 6 stopped part way, no finger: picked %@, moving %d -- %@", picked.accessibilityIdentifier ?: @"none",
          moving, right ? @"ok" : @"WRONG");

    // 7 The queue: Csm, Dark Knight Dummo, Deep End (playing), Death Metal, Eldia's Saviour; at rest on the cell of item 1.
    NSArray *queue = @[@"Csm", @"Dark Knight Dummo", @"Deep End", @"Death Metal", @"Eldia's Saviour"];
    [self pageTo:1];
    UIView *rest = SGRPickCoverTilt(self.tilts, sg_cellClass, &moving);
    NSInteger anchorItem = SGRCoverTiltItem(rest, sg_cellClass), anchorIndex = 2;
    self.list.contentOffset = CGPointMake(1.4 * self.list.bounds.size.width, 0);
    [self.list layoutIfNeeded];
    NSMutableArray *seen = [NSMutableArray array];
    BOOL sliding = NO;
    for (UIView *tilt in self.tilts) {
        NSInteger item = SGRCoverTiltItem(tilt, sg_cellClass);
        NSInteger index = SGRCoverQueueIndex(item, anchorItem, anchorIndex, (NSInteger)queue.count);
        NSString *song = index == NSNotFound ? @"none" : queue[index];
        [seen addObject:[NSString stringWithFormat:@"cell %ld %@", (long)item, song]];
        if (item == 2 && [song isEqualToString:@"Death Metal"]) sliding = YES;
    }
    NSInteger before = SGRCoverQueueIndex(0, anchorItem, anchorIndex, (NSInteger)queue.count);
    NSInteger pastEnd = SGRCoverQueueIndex(4, anchorItem, anchorIndex, (NSInteger)queue.count);
    right = anchorItem == 1 && sliding && before == 1 && pastEnd == NSNotFound;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 7 songs of the cells mid-swipe: %@; cell 0 is song %ld, cell 4 is %@ -- %@",
          [seen componentsJoinedByString:@", "], (long)before, pastEnd == NSNotFound ? @"none" : @"a song", right ? @"ok" : @"WRONG");

    // 8 As on the phone (1 December): cells numbered from 5000, a queue with no songs before the playing one.
    NSString *(^name)(id) = ^NSString *(id song) { return song; };
    NSDictionary *map = SGRCoverCellSongs(nil, 5000, @[@"Death Metal", @"Deep End", @"Eldia's Saviour"], 0, 8, name);
    BOOL first = [map[@5000] isEqual:@"Death Metal"] && [map[@5001] isEqual:@"Deep End"] && !map[@4999];
    // a quick swipe on through Deep End and Eldia's Saviour, at rest next on cell 5003: what the cells had is kept
    map = SGRCoverCellSongs(map, 5003, @[@"I Can't Handle Change", @"I Know", @"Like That"], 0, 8, name);
    BOOL back = [map[@5000] isEqual:@"Death Metal"] && [map[@5001] isEqual:@"Deep End"] && [map[@5003] isEqual:@"I Can't Handle Change"]
        && [map[@5005] isEqual:@"Like That"];
    // another queue, numbered from 5000 again: cell 5000 is another song now, so nothing of the old is kept
    NSDictionary *fresh = SGRCoverCellSongs(map, 5000, @[@"Breathe", @"Sorry Bout That"], 0, 8, name);
    BOOL dropped = [fresh[@5000] isEqual:@"Breathe"] && !fresh[@5002] && !fresh[@5003];
    right = first && back && dropped;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 8 the cells' songs: at rest on Death Metal %d, three cells on the cells before still known %d, "
          @"another queue forgets the old %d -- %@", first, back, dropped, right ? @"ok" : @"WRONG");

    // 9 Death Metal, then 12 songs skipped on and at rest there, then back: Death Metal's cell is still known, as the
    // player keeps every cell (NSIntegerMax); kept to 8 it was not.
    NSDictionary *start = SGRCoverCellSongs(nil, 5000, @[@"Death Metal", @"Deep End", @"Eldia's Saviour"], 0, NSIntegerMax, name);
    NSDictionary *far = SGRCoverCellSongs(start, 5012, @[@"Song 13", @"Song 14"], 0, NSIntegerMax, name);
    NSDictionary *farOld = SGRCoverCellSongs(start, 5012, @[@"Song 13", @"Song 14"], 0, 8, name);
    right = [far[@5000] isEqual:@"Death Metal"] && [far[@5012] isEqual:@"Song 13"] && !farOld[@5000];
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 9 12 songs on and back: Death Metal's cell known %d (with the old limit of 8: %d) -- %@",
          [far[@5000] isEqual:@"Death Metal"], farOld[@5000] != nil, right ? @"ok" : @"WRONG");

    NSLog(@"[harness] playercover checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
