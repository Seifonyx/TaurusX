// Spotify's side drawer list (SideDrawerListCollectionView, trees/test6.txt) as a self-sizing list of rows, with
// App/DrawerAddAccount.x on it. "Add account" opens a sign-in that cannot come back in LiveContainer, so the row
// must be gone: not seen, not tappable, and the rows after it closed up with no gap. Checked on the first layout and
// again after the list is reloaded with the row somewhere else (cells are reused). The log ends with
// "drawer checks: n of 2 right -- PASS" or "-- FAIL".
#import <UIKit/UIKit.h>

@interface _TtC23SideDrawer_ListPageImpl28SideDrawerListCollectionView : UICollectionView @end
@implementation _TtC23SideDrawer_ListPageImpl28SideDrawerListCollectionView @end

@interface DrawerRow : UICollectionViewCell
@property (nonatomic, strong) UILabel *label;
@end

@implementation DrawerRow
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _label = [UILabel new];
    _label.textColor = UIColor.whiteColor;
    _label.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _label.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_label];
    [NSLayoutConstraint activateConstraints:@[
        [_label.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:20],
        [_label.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16],
        [_label.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-16],
    ]];
    self.contentView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    return self;
}
@end

@interface HarnessDelegate : UIResponder <UIApplicationDelegate, UICollectionViewDataSource>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    UICollectionView *_list;
    NSArray<NSString *> *_rows;
    NSUInteger _checks, _failures;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    _rows = @[@"Your plan", @"Seif", @"Add account", @"What's new", @"Listening stats", @"Recents", @"Settings and privacy"];

    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                  heightDimension:[NSCollectionLayoutDimension estimatedDimension:56]];
    NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:size];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[item]];
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSection:[NSCollectionLayoutSection sectionWithGroup:group]];
    _list = [[_TtC23SideDrawer_ListPageImpl28SideDrawerListCollectionView alloc] initWithFrame:CGRectInset(root.view.bounds, 0, 80)
                                                                          collectionViewLayout:layout];
    _list.backgroundColor = UIColor.blackColor;
    [_list registerClass:DrawerRow.class forCellWithReuseIdentifier:@"row"];
    _list.dataSource = self;
    [root.view addSubview:_list];
    [self.window makeKeyAndVisible];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self check:@"1 first layout"];
        // Reloaded with the row moved, so a reused cell that held it now holds another row and the reverse.
        self->_rows = @[@"Add account", @"Your plan", @"Seif", @"What's new", @"Listening stats", @"Recents", @"Settings and privacy"];
        [self->_list reloadData];
        // Counted from the reload, not from launch: on a busy CI machine both waits ran out together and the second
        // check read the list before the reload had laid it out (0 rows shown).
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self check:@"2 reloaded, row moved"];
            NSLog(@"[harness] drawer checks: %lu of %lu right -- %@", (unsigned long)(self->_checks - self->_failures),
                  (unsigned long)self->_checks, self->_failures ? @"FAIL" : @"PASS");
        });
    });
    return YES;
}

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return _rows.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    DrawerRow *row = [view dequeueReusableCellWithReuseIdentifier:@"row" forIndexPath:path];
    row.label.text = _rows[path.item];
    return row;
}

- (void)check:(NSString *)step {
    [_list layoutIfNeeded];
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    NSArray<DrawerRow *> *cells = [_list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return a.frame.origin.y < b.frame.origin.y ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSMutableArray<NSString *> *shown = [NSMutableArray array];
    CGFloat bottom = -1;
    for (DrawerRow *cell in cells) {
        BOOL add = [cell.label.text isEqualToString:@"Add account"];
        BOOL seen = !cell.hidden && cell.alpha > 0.01 && !cell.contentView.hidden && cell.bounds.size.height > 0.5;
        if (add) {
            if (seen) [wrong addObject:[NSString stringWithFormat:@"Add account still shown (%.0f pt tall)", cell.bounds.size.height]];
            CGPoint middle = [_list convertPoint:CGPointMake(CGRectGetMidX(cell.frame), CGRectGetMidY(cell.frame)) toView:nil];
            UIView *hit = [self.window hitTest:middle withEvent:nil];
            if (hit && [hit isDescendantOfView:cell] && cell.bounds.size.height > 0.5) [wrong addObject:@"Add account still takes a tap"];
            continue;
        }
        if (!seen) [wrong addObject:[NSString stringWithFormat:@"\"%@\" hidden too", cell.label.text]];
        if (bottom >= 0 && CGRectGetMinY(cell.frame) - bottom > 0.5)
            [wrong addObject:[NSString stringWithFormat:@"%.0f pt gap above \"%@\"", CGRectGetMinY(cell.frame) - bottom, cell.label.text]];
        bottom = CGRectGetMaxY(cell.frame);
        [shown addObject:cell.label.text];
    }
    if (shown.count != _rows.count - 1) [wrong addObject:[NSString stringWithFormat:@"%lu rows shown, want %lu", (unsigned long)shown.count, (unsigned long)_rows.count - 1]];
    _checks++;
    if (wrong.count) _failures++;
    NSLog(@"[harness] check %@: shown [%@] -- %@", step, [shown componentsJoinedByString:@", "],
          wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
