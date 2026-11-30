// Items hidden from Your Library (Redesigned/Library/LibraryHide.m) on real collection views: a flow layout and the
// system's list layout, rows of 64 pt with 8 between them (the flow one), told to the hiding layout as Spotify's rows
// are, from their cells once laid out. Checks:
//   1 Liked Songs and Local Files hidden at the top (flow): the third row now first, at the top; both cells hidden;
//     the content two slots shorter
//   2 a row in the middle hidden: the rows before it where they were, the rows after it up by one slot
//   3 the same as 1 on the system's list layout
//   4 shown again: every row back where it was; and in a grid of two columns nothing is hidden
// The log ends with "libraryhide checks: n of 4 right -- PASS".
#import <UIKit/UIKit.h>
#import "LibraryHide.h"

static NSArray<NSString *> *titles(void) {
    return @[@"Liked Songs", @"Local Files", @"English", @"Gym", @"Old stuff", @"Yeat", @"Chill", @"Road trip", @"Focus", @"Sleep"];
}

@interface HarnessCell : UICollectionViewCell
@property (nonatomic, strong) UILabel *title;
@end
@implementation HarnessCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _title = [[UILabel alloc] initWithFrame:CGRectMake(72, 8, 200, 22)];
    [self.contentView addSubview:_title];
    return self;
}
@end

@interface HarnessList : NSObject <UICollectionViewDataSource>
@property (nonatomic, strong) UICollectionView *view;
@end
@implementation HarnessList
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return titles().count; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    HarnessCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"row" forIndexPath:path];
    cell.title.text = titles()[path.item];
    return cell;
}
@end

static HarnessList *makeList(UICollectionViewLayout *layout, UIView *root) {
    HarnessList *list = [HarnessList new];
    list.view = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 60, root.bounds.size.width, 600) collectionViewLayout:layout];
    [list.view registerClass:HarnessCell.class forCellWithReuseIdentifier:@"row"];
    list.view.dataSource = list;
    [root addSubview:list.view];
    [list.view layoutIfNeeded];
    return list;
}

// What Spotify's rows do as they are laid out (LibraryHideRows.x), then the layout pass that follows.
static void settle(HarnessList *list) {
    for (int pass = 0; pass < 3; pass++) {
        for (HarnessCell *cell in list.view.visibleCells) SGRLibraryHideNoteCell(list.view, cell, cell.title.text);
        [list.view setNeedsLayout];
        [list.view layoutIfNeeded];
    }
}

static CGFloat yOf(HarnessList *list, NSInteger item) {
    return CGRectGetMinY([list.view.collectionViewLayout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:item inSection:0]].frame);
}

static BOOL hiddenCell(HarnessList *list, NSInteger item) {
    UICollectionViewCell *cell = [list.view cellForItemAtIndexPath:[NSIndexPath indexPathForItem:item inSection:0]];
    return !cell || cell.hidden;
}

static UICollectionViewFlowLayout *flow(void) {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(UIScreen.mainScreen.bounds.size.width, 64);
    layout.minimumLineSpacing = 8;
    return layout;
}

static UICollectionViewLayout *systemList(void) {
    UICollectionLayoutListConfiguration *configuration = [[UICollectionLayoutListConfiguration alloc] initWithAppearance:UICollectionLayoutListAppearancePlain];
    configuration.showsSeparators = NO;
    UICollectionViewCompositionalLayout *layout = [UICollectionViewCompositionalLayout layoutWithListConfiguration:configuration];
    return layout;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(run) withObject:nil afterDelay:0.3];
    return YES;
}

- (void)run {
    UIView *root = self.window.rootViewController.view;
    NSUInteger checks = 0, failures = 0;
    for (NSString *title in titles()) SGRLibrarySetHidden(title, NO);

    // 1
    HarnessList *list = makeList(flow(), root);
    settle(list);
    CGFloat slot = yOf(list, 1) - yOf(list, 0), firstY = yOf(list, 0);
    CGFloat height = list.view.collectionViewLayout.collectionViewContentSize.height;
    NSMutableArray<NSNumber *> *before = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles().count; i++) [before addObject:@(yOf(list, i))];
    SGRLibrarySetHidden(@"Liked Songs", YES);
    SGRLibrarySetHidden(@"Local Files", YES);
    settle(list);
    CGFloat shorter = height - list.view.collectionViewLayout.collectionViewContentSize.height;
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    if (fabs(yOf(list, 2) - firstY) > 0.5) [wrong addObject:[NSString stringWithFormat:@"English at %.0f, want %.0f", yOf(list, 2), firstY]];
    if (!hiddenCell(list, 0) || !hiddenCell(list, 1)) [wrong addObject:@"hidden rows still shown"];
    if (fabs(shorter - 2 * slot) > 0.5) [wrong addObject:[NSString stringWithFormat:@"content %.0f shorter, want %.0f", shorter, 2 * slot]];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 1 two hidden at the top: English at %.0f, slot %.0f, content %.0f shorter -- %@", yOf(list, 2), slot, shorter,
          wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

    // 2
    SGRLibrarySetHidden(@"Liked Songs", NO);
    SGRLibrarySetHidden(@"Local Files", NO);
    SGRLibrarySetHidden(@"Old stuff", YES);
    settle(list);
    wrong = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++)
        if (fabs(yOf(list, i) - before[i].doubleValue) > 0.5) [wrong addObject:[NSString stringWithFormat:@"row %ld moved", (long)i]];
    for (NSInteger i = 5; i < 8; i++)
        if (fabs(yOf(list, i) - (before[i].doubleValue - slot)) > 0.5) [wrong addObject:[NSString stringWithFormat:@"row %ld at %.0f, want %.0f", (long)i, yOf(list, i), before[i].doubleValue - slot]];
    if (!hiddenCell(list, 4)) [wrong addObject:@"Old stuff still shown"];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 2 one hidden in the middle: Yeat at %.0f (was %.0f) -- %@", yOf(list, 5), before[5].doubleValue,
          wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");
    SGRLibrarySetHidden(@"Old stuff", NO);
    [list.view removeFromSuperview];

    // 3
    HarnessList *system = makeList(systemList(), root);
    settle(system);
    CGFloat systemFirst = yOf(system, 0), systemSlot = yOf(system, 1) - yOf(system, 0);
    SGRLibrarySetHidden(@"Liked Songs", YES);
    SGRLibrarySetHidden(@"Local Files", YES);
    settle(system);
    BOOL systemRight = fabs(yOf(system, 2) - systemFirst) < 0.5 && hiddenCell(system, 0) && hiddenCell(system, 1);
    checks++;
    if (!systemRight) failures++;
    NSLog(@"[harness] check 3 the system's list layout: English at %.0f, want %.0f (slot %.0f) -- %@", yOf(system, 2), systemFirst, systemSlot,
          systemRight ? @"ok" : @"WRONG");

    // 4
    SGRLibrarySetHidden(@"Liked Songs", NO);
    SGRLibrarySetHidden(@"Local Files", NO);
    settle(system);
    BOOL back = fabs(yOf(system, 0) - systemFirst) < 0.5 && fabs(yOf(system, 2) - (systemFirst + 2 * systemSlot)) < 0.5 && !hiddenCell(system, 0);
    [system.view removeFromSuperview];
    UICollectionViewFlowLayout *gridLayout = flow();
    gridLayout.itemSize = CGSizeMake(UIScreen.mainScreen.bounds.size.width / 2 - 10, 120);
    HarnessList *grid = makeList(gridLayout, root);
    settle(grid);
    CGFloat gridY = yOf(grid, 2);
    SGRLibrarySetHidden(@"Liked Songs", YES);
    settle(grid);
    BOOL gridKept = fabs(yOf(grid, 2) - gridY) < 0.5;
    SGRLibrarySetHidden(@"Liked Songs", NO);
    checks++;
    if (!back || !gridKept) failures++;
    NSLog(@"[harness] check 4 shown again: rows back %d; grid left alone %d -- %@", back, gridKept, back && gridKept ? @"ok" : @"WRONG");

    NSLog(@"[harness] libraryhide checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
