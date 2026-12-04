// The update sheet (App/About/Update.m) as people see it: a release newer than this build (0.60.6.60) stored as the
// update check stores one, with an earlier one between, and the sheet opened. Its screenshot is kept ("keep the
// screenshot"). Checks: the notes parsed into sections, an unstructured note given the plain line, the sheet's name,
// Test build badge, size and "You have", What's New with both versions and their sections, Update and Not Now, and
// Vesper's pixel player beside the name.
// Logs "updatesheet checks: n of m right -- PASS".
#import <UIKit/UIKit.h>
#import "About.h"

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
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

// One line in the log: test.sh keeps only the lines that say [harness].
static NSString *oneLine(id value) {
    return [[value description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
}

static NSString *const kNewest = @"### New\n- A redesigned update screen.\n### Improved\n- Settings live in one place.\n### Fixed\n- Results always arrive.";
static NSString *const kEarlier = @"### New\n- Tests wait in a card at the top.";

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    NSArray *sections = SGUpdateNoteSections(kNewest);
    check(sections.count == 3 && [sections[0][@"title"] isEqualToString:@"New"] && [sections[0][@"items"] count] == 1,
          [NSString stringWithFormat:@"notes in sections: %@", oneLine(sections)]);
    NSArray *plain = SGUpdateNoteSections(@"Test build: not released.\n\nfix stuff in the bar");
    check(plain.count == 1, [NSString stringWithFormat:@"unstructured notes, one plain section: %@", oneLine(plain)]);

    [NSUserDefaults.standardUserDefaults setObject:@{
        @"version": @"0.60.6.62", @"url": @"https://example.invalid", @"notes": kNewest, @"test": @YES, @"size": @4512000,
        @"date": @"2026-12-02T10:00:00Z",
        @"history": @[@{@"version": @"0.60.6.62", @"date": @"2026-12-02T10:00:00Z", @"notes": kNewest, @"test": @YES},
                      @{@"version": @"0.60.6.61", @"date": @"2026-12-01T10:00:00Z", @"notes": kEarlier, @"test": @YES},
                      @{@"version": @"0.60.6.60", @"date": @"2026-11-30T10:00:00Z", @"notes": @"old", @"test": @YES}]}
        forKey:@"spotifyglass.update.taurus.latest"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGUpdateInstall();
        [self performSelector:@selector(look) withObject:nil afterDelay:2];
    });
    return YES;
}

- (void)look {
    UIViewController *sheet = self.window.rootViewController.presentedViewController;
    check([NSStringFromClass(sheet.class) isEqualToString:@"SGUpdateSheet"], [NSString stringWithFormat:@"the sheet shown: %@", sheet]);
    NSMutableArray<NSString *> *shown = [NSMutableArray array];
    NSMutableArray<NSString *> *buttons = [NSMutableArray array];
    __block NSString *notes = @"";
    if (sheet) eachView(sheet.view, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class] && !view.hidden && ((UILabel *)view).text.length) {
            NSString *text = ((UILabel *)view).attributedText.string ?: ((UILabel *)view).text;
            [shown addObject:text];
            if ([text containsString:@"0.60.6.61"] && text.length > notes.length) notes = text;
        }
        if ([view isKindOfClass:UIButton.class]) [buttons addObject:[(UIButton *)view titleForState:UIControlStateNormal] ?: @""];
    });
    BOOL meta = NO;
    for (NSString *text in shown) if ([text containsString:@"MB"] && [text containsString:@"You have 0.60.6.60"]) meta = YES;
    check([shown containsObject:@"Vesper 0.60.6.62"] && [shown containsObject:@"Test build"] && meta,
          [NSString stringWithFormat:@"name, Test build badge, size and the version in use: %@", oneLine(shown)]);
    check([shown containsObject:@"What's New"] && [notes containsString:@"0.60.6.62"] && [notes containsString:@"Improved"] &&
          [notes containsString:@"A redesigned update screen."] && [notes containsString:@"Tests wait in a card"] &&
          ![notes containsString:@"old"],
          [NSString stringWithFormat:@"What's New, both newer versions with their sections: %@", oneLine(notes)]);
    check([buttons containsObject:@"Update"] && [buttons containsObject:@"Not Now"], [NSString stringWithFormat:@"buttons: %@", oneLine(buttons)]);
    // Vesper's pixel player with its mark on the screen, where the plain square was: whole, on screen, the name beside
    // it, its screen's lit navy showing.
    __block UIImageView *art = nil;
    __block UILabel *name = nil;
    if (sheet) eachView(sheet.view, ^(UIView *view) {
        if ([view.accessibilityIdentifier isEqualToString:@"vesper.art.update"]) art = (UIImageView *)view;
        if ([view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqualToString:@"Vesper 0.60.6.62"]) name = (UILabel *)view;
    });
    CGRect artFrame = art ? [art convertRect:art.bounds toView:sheet.view] : CGRectZero;
    CGRect nameFrame = name ? [name convertRect:name.bounds toView:sheet.view] : CGRectZero;
    NSUInteger lit = 0;
    if (art.image) {
        CGImageRef image = art.image.CGImage;
        size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
        uint8_t *bytes = calloc(w * h * 4, 1);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(bytes, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextDrawImage(context, CGRectMake(0, 0, w, h), image);
        for (size_t i = 0; i < w * h; i++) if (bytes[i * 4 + 3] > 200 && bytes[i * 4 + 2] > 200 && bytes[i * 4] < 100) lit++;
        CGContextRelease(context); CGColorSpaceRelease(space); free(bytes);
    }
    check(art && !art.hidden && art.alpha > 0.9 && CGRectContainsRect(sheet.view.bounds, artFrame) && artFrame.size.height >= 60 &&
          artFrame.size.height <= 90 && CGRectGetMinX(nameFrame) >= CGRectGetMaxX(artFrame) && lit > 20,
          [NSString stringWithFormat:@"Vesper's pixel player: %@ at %@, the name from x %.0f, %lu lit navy pixels",
           art ? @"shown" : @"missing", NSStringFromCGRect(artFrame), CGRectGetMinX(nameFrame), (unsigned long)lit]);
    NSLog(@"[harness] keep the screenshot");

    // Settings' Update row (the one-page Settings' only way to update, 3 December): the newer build to install; with
    // none newer, this build's number and up to date, or Checking… while a check runs.
    NSString *offer = SGUpdateRowText(NO);
    [NSUserDefaults.standardUserDefaults setObject:@{@"version": @"0.60.6.60", @"url": @"https://example.invalid", @"notes": @"",
                                                     @"date": @"2026-11-30T10:00:00Z"} forKey:@"spotifyglass.update.taurus.latest"];
    NSString *current = SGUpdateRowText(NO), *checking = SGUpdateRowText(YES);
    check([offer isEqualToString:@"Install 0.60.6.62"] && [current isEqualToString:@"0.60.6.60 · up to date"] &&
          [checking isEqualToString:@"Checking…"],
          [NSString stringWithFormat:@"the Update row: newer \"%@\", none newer \"%@\", checking \"%@\"", offer, current, checking]);
    NSLog(@"[harness] updatesheet checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
