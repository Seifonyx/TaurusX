// TaurusX's rows drawn as Spotify's own settings rows (SGModPage's spotifyStyle, Settings/SGPageStyle.m), under a
// stand-in for Spotify's Settings list as the phone's dump of 2 December shows it: titles 20pt white, second lines
// 17pt #B3B3B3, in a font that is not the system's (Georgia here, so taking it over shows). Its screenshot is kept.
// Checks: the fonts read off the list; a grouped table with no lines; full-width rows with no card; Spotify's
// fonts, grey, 12pt sides and a white icon; the text where Spotify's starts; a heading in its font; a value in its
// grey; rows at least as tall as Spotify's. Logs "spotifyrows checks: n of m right -- PASS".
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIScrollView *list;
@property (nonatomic, strong) SGModPage *page;
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

static void eachView(UIView *view, void (^fn)(UIView *)) {
    fn(view);
    for (UIView *sub in view.subviews) eachView(sub, fn);
}

static BOOL isGrey(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    return fabs(r - 0xB3 / 255.0) < 0.01 && fabs(g - 0xB3 / 255.0) < 0.01 && fabs(b - 0xB3 / 255.0) < 0.01;
}

static UILabel *labelIn(UIView *root, NSString *text) {
    __block UILabel *found = nil;
    eachView(root, ^(UIView *view) {
        if (!found && [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqualToString:text]) found = (UILabel *)view;
    });
    return found;
}

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    CGFloat width = root.view.bounds.size.width;
    self.list = [[UIScrollView alloc] initWithFrame:root.view.bounds];
    self.list.backgroundColor = UIColor.blackColor;
    [root.view addSubview:self.list];
    NSArray *rows = @[@[@"Account", @"Username • Free Premium for friends"], @[@"Playback", @"Gapless playback • Autoplay"],
                      @[@"Notifications", @"Push • Email"], @[@"About", @"Version • Privacy Policy"]];
    UIColor *grey = [UIColor colorWithRed:0xB3 / 255.0 green:0xB3 / 255.0 blue:0xB3 / 255.0 alpha:1];
    CGFloat y = 60;
    for (NSArray *row in rows) {
        UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake(12, y + 20, 24, 24)];
        icon.image = [UIImage systemImageNamed:@"person"];
        icon.tintColor = UIColor.whiteColor;
        [self.list addSubview:icon];
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(48, y + 8, width - 96, 24)];
        title.text = row[0];
        title.font = [UIFont fontWithName:@"Georgia" size:20];
        title.textColor = UIColor.whiteColor;
        [self.list addSubview:title];
        UILabel *line = [[UILabel alloc] initWithFrame:CGRectMake(48, y + 36, width - 96, 20)];
        line.text = row[1];
        line.font = [UIFont fontWithName:@"Georgia" size:17];
        line.textColor = grey;
        [self.list addSubview:line];
        y += 64;
    }
    UILabel *logout = [[UILabel alloc] initWithFrame:CGRectMake(150, y + 10, 90, 20)];
    logout.text = @"Log out";
    logout.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    logout.textColor = UIColor.blackColor;
    logout.backgroundColor = UIColor.whiteColor;
    [self.list addSubview:logout];
    y += 50;

    SGModRow *lyrics = SGWithSymbol(SGPageRow(@"Lyrics", ^UIViewController *{ return [UIViewController new]; }), @"quote.bubble");
    SGModRow *flash = SGWithSymbol(SGPageRow(@"Flashlight sync", ^UIViewController *{ return [UIViewController new]; }), @"flashlight.on.fill");
    flash.value = ^NSString *{ return @"Off"; };
    SGModRow *gapless = SGWithSymbol(SGSwitchRow(@"Smooth skips", @"Fades one song into the next", @"harness.smoothSkips"), @"forward");
    self.page = [[SGModPage alloc] initWithTitle:@"TaurusX" intro:nil
                                        sections:@[SGSection(@"Player", @[lyrics, flash, gapless])] footer:nil];
    self.page.spotifyStyle = YES;
    [root addChildViewController:self.page];
    UITableView *table = self.page.tableView;
    table.scrollEnabled = NO;
    table.backgroundColor = UIColor.clearColor;
    table.frame = CGRectMake(0, y, width, 420);
    [self.list addSubview:table];
    [self.page didMoveToParentViewController:root];
    self.list.contentSize = CGSizeMake(width, y + 420);
    [self performSelector:@selector(readLook) withObject:nil afterDelay:1];
    return YES;
}

- (void)readLook {
    UITableView *table = self.page.tableView;
    BOOL found = SGSpotifyLookFrom(self.list, table);
    UIFont *title = SGSpotifyTitleFont(), *subtitle = SGSpotifySubtitleFont();
    check(found && [title.familyName isEqualToString:@"Georgia"] && title.pointSize == 20 &&
          [subtitle.familyName isEqualToString:@"Georgia"] && subtitle.pointSize == 17,
          [NSString stringWithFormat:@"Spotify's fonts read off its list (%d): %@ %.0f, %@ %.0f", found, title.fontName,
           title.pointSize, subtitle.fontName, subtitle.pointSize]);
    [table reloadData];
    [table layoutIfNeeded];
    [self performSelector:@selector(look) withObject:nil afterDelay:1];
}

- (void)look {
    UITableView *table = self.page.tableView;
    check(table.style == UITableViewStyleGrouped && table.separatorStyle == UITableViewCellSeparatorStyleNone,
          [NSString stringWithFormat:@"a grouped table with no lines: style %ld, separators %ld", (long)table.style, (long)table.separatorStyle]);
    UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    CGFloat alpha = 1;
    [cell.backgroundColor getWhite:NULL alpha:&alpha];
    check(cell && cell.frame.origin.x == 0 && fabs(cell.frame.size.width - table.bounds.size.width) < 0.5 && alpha == 0,
          [NSString stringWithFormat:@"a full-width row with no card: %@, background alpha %.2f", NSStringFromCGRect(cell.frame), alpha]);
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    CGFloat white = 0;
    [content.imageProperties.tintColor getWhite:&white alpha:NULL];
    check([content isKindOfClass:UIListContentConfiguration.class] && [content.textProperties.font.familyName isEqualToString:@"Georgia"] &&
          content.textProperties.font.pointSize == 20 && content.directionalLayoutMargins.leading == 12 && content.image && white > 0.99,
          [NSString stringWithFormat:@"Spotify's title font, 12pt sides, a white icon: %@ %.0f, leading %.0f, icon %d white %.2f",
           content.textProperties.font.fontName, content.textProperties.font.pointSize, content.directionalLayoutMargins.leading,
           content.image != nil, white]);
    UILabel *lyrics = labelIn(cell, @"Lyrics");
    CGFloat x = lyrics ? [lyrics convertRect:lyrics.bounds toView:table].origin.x : -1;
    check(x >= 46 && x <= 50, [NSString stringWithFormat:@"the title starts where Spotify's does (48): %.1f", x]);
    UIView *header = [table headerViewForSection:0] ?: [table.delegate tableView:table viewForHeaderInSection:0];
    UILabel *heading = labelIn(header, @"Player");
    check(heading && [heading.font.familyName isEqualToString:@"Georgia"] && heading.frame.origin.x == 12,
          [NSString stringWithFormat:@"the heading in Spotify's font at 12: %@ at %.0f", heading.font.fontName, heading.frame.origin.x]);
    UITableViewCell *flash = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    UILabel *value = labelIn(flash.accessoryView, @"Off");
    check(value && [value.font.familyName isEqualToString:@"Georgia"] && value.font.pointSize == 17 && isGrey(value.textColor),
          [NSString stringWithFormat:@"a value in Spotify's 17pt grey: %@ %.0f", value.font.fontName, value.font.pointSize]);
    UITableViewCell *smooth = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
    UIListContentConfiguration *two = (UIListContentConfiguration *)smooth.contentConfiguration;
    check(cell.frame.size.height >= 56 && isGrey(two.secondaryTextProperties.color) &&
          [two.secondaryTextProperties.font.familyName isEqualToString:@"Georgia"],
          [NSString stringWithFormat:@"rows as tall as Spotify's (56+): %.1f, a second line in its grey and font: %@",
           cell.frame.size.height, two.secondaryTextProperties.font.fontName]);
    NSLog(@"[harness] keep the screenshot");
    NSLog(@"[harness] spotifyrows checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
