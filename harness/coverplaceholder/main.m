// A cover the mod puts in Spotify's image view (Shared/LocalFiles/CoverPlaceholder.x). Encore's image view holds the
// picture's UIImageView and a PlaceholderView beside it, shown over the picture while Spotify's loading has nothing;
// the mod's cover for a local file was under it (the player flashed the cover, then showed the grey placeholder).
// Stand-ins of both classes are made before the tweak's hooks go in, under Spotify's names. Checks:
//   1 the mod's cover set: the placeholder is hidden
//   2 Spotify's own picture set again: the placeholder is back as Spotify had it
//   3 a placeholder added after the cover is hidden too; one outside Encore's image view is left alone
// The log ends with "coverplaceholder checks: n of 3 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Shared/LocalFiles/LocalFiles.h"

static Class sg_encore, sg_placeholder;

// Before the tweak's own constructor, which hooks the class by name.
__attribute__((constructor(101))) static void makeStandIns(void) {
    sg_encore = objc_allocateClassPair(UIView.class, "_TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView", 0);
    objc_registerClassPair(sg_encore);
    sg_placeholder = objc_allocateClassPair(UIView.class, "_TtC10EncoreKit15PlaceholderView", 0);
    objc_registerClassPair(sg_placeholder);
}

static UIImage *picture(UIColor *color) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        UIRectFill(CGRectMake(0, 0, 8, 8));
    }];
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    NSUInteger checks = 0, failures = 0;
    UIView *root = self.window.rootViewController.view;

    UIView *holder = [[sg_encore alloc] initWithFrame:CGRectMake(20, 80, 300, 300)];
    UIImageView *image = [[UIImageView alloc] initWithFrame:holder.bounds];
    UIView *placeholder = [[sg_placeholder alloc] initWithFrame:holder.bounds];
    [holder addSubview:image];
    [holder addSubview:placeholder];
    [root addSubview:holder];
    UIImage *spotify = picture(UIColor.darkGrayColor);
    image.image = spotify;
    [holder layoutIfNeeded];

    // 1
    UIImage *cover = SGMarkedCover(picture(UIColor.redColor));
    image.image = cover;
    BOOL hidden = placeholder.alpha == 0;
    checks++;
    if (!hidden) failures++;
    NSLog(@"[harness] check 1 the mod's cover: placeholder alpha %.0f -- %@", placeholder.alpha, hidden ? @"ok" : @"WRONG (drawn over the cover)");

    // 2
    image.image = spotify;
    [holder setNeedsLayout];
    [holder layoutIfNeeded];
    BOOL back = placeholder.alpha == 1;
    checks++;
    if (!back) failures++;
    NSLog(@"[harness] check 2 Spotify's picture again: placeholder alpha %.0f -- %@", placeholder.alpha, back ? @"ok" : @"WRONG");

    // 3
    image.image = cover;
    UIView *late = [[sg_placeholder alloc] initWithFrame:holder.bounds];
    [holder addSubview:late];
    UIView *elsewhere = [[UIView alloc] initWithFrame:CGRectMake(0, 400, 100, 100)];
    UIImageView *otherImage = [[UIImageView alloc] initWithFrame:elsewhere.bounds];
    UIView *otherPlaceholder = [[sg_placeholder alloc] initWithFrame:elsewhere.bounds];
    [elsewhere addSubview:otherImage];
    [elsewhere addSubview:otherPlaceholder];
    [root addSubview:elsewhere];
    otherImage.image = cover;
    [elsewhere layoutIfNeeded];
    BOOL right = late.alpha == 0 && otherPlaceholder.alpha == 1;
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check 3 added late %.0f, outside Encore %.0f -- %@", late.alpha, otherPlaceholder.alpha, right ? @"ok" : @"WRONG");

    NSLog(@"[harness] coverplaceholder checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
