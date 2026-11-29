// The player's header row as Spotify builds it -- the close button, the playlist name and the more button in
// _TtC20NowPlaying_ModesImpl18HeaderElementsUnit's 48 pt row -- with Redesigned/Player/PlayerHeader.x on it, so
// the glass pill behind the name can be checked on the simulator.
//
// The name sits in a marquee box sized to the words that clips what is drawn past it, the words centred on the
// screen. That box is what cut the pill flat at one end on the phone (0.60.6.11 to 0.60.6.16).
//
// The name changes, fades, grows longer than the room and is scaled; after each step the pill is checked:
// shown, centred on the words, wider than them, and not cut by any view above it. The log ends with
// "header checks: n of 4 right -- PASS" or "-- FAIL".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface _TtC20NowPlaying_ModesImpl18HeaderElementsUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl18HeaderElementsUnit @end
@interface _TtC20NowPlaying_ModesImpl23InformationElementsUnit : UIViewController @end
@implementation _TtC20NowPlaying_ModesImpl23InformationElementsUnit @end
@interface MockEncoreButton : UIControl @end
@implementation MockEncoreButton @end

static void after(NSTimeInterval seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

static UIView *glyphButton(UIView *parent, CGRect frame, NSString *symbol, NSString *identifier) {
    UIView *button = [[MockEncoreButton alloc] initWithFrame:frame];
    button.accessibilityIdentifier = identifier;
    UIImageView *glyph = [[UIImageView alloc] initWithFrame:CGRectInset(button.bounds, 12, 12)];
    glyph.image = [UIImage systemImageNamed:symbol];
    glyph.contentMode = UIViewContentModeScaleAspectFit;
    glyph.tintColor = UIColor.whiteColor;
    [button addSubview:glyph];
    [parent addSubview:button];
    return button;
}

// A busy picture behind the row, so the glass and its edges show in the screenshots.
static UIImage *backdrop(CGSize size) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        for (int i = 0; i < 24; i++) {
            [[UIColor colorWithHue:i / 24.0 saturation:0.7 brightness:0.85 alpha:1] setFill];
            UIRectFill(CGRectMake(i * size.width / 24, 0, size.width / 24 + 1, size.height));
        }
    }];
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    UIViewController *_unit;
    UIView *_header, *_nameClip;
    UILabel *_name;
    NSUInteger _checks, _failures;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *root = [UIViewController new];
    self.window.rootViewController = root;
    CGFloat W = root.view.bounds.size.width;
    UIImageView *back = [[UIImageView alloc] initWithFrame:root.view.bounds];
    back.image = backdrop(root.view.bounds.size);
    [root.view addSubview:back];

    // The row (trees/clean/player/01.txt:91): a 402x48 view, the buttons at its ends, the name between.
    UIView *player = [[UIView alloc] initWithFrame:root.view.bounds];
    [root.view addSubview:player];
    _header = [[UIView alloc] initWithFrame:CGRectMake(0, 62, W, 48)];
    [player addSubview:_header];
    glyphButton(_header, CGRectMake(12, 0, 48, 48), @"chevron.down", @"now-playing-minimize-button");
    glyphButton(_header, CGRectMake(W - 60, 0, 48, 48), @"ellipsis", @"Context menu");
    UIView *slot = [[UIView alloc] initWithFrame:CGRectMake(60, 0, W - 120, 48)];
    [_header addSubview:slot];
    _nameClip = [[UIView alloc] initWithFrame:CGRectZero];
    _nameClip.clipsToBounds = YES;
    [slot addSubview:_nameClip];
    _name = [UILabel new];
    _name.textAlignment = NSTextAlignmentCenter;
    [_nameClip addSubview:_name];
    [self name:@"Melancholies"];

    _unit = [_TtC20NowPlaying_ModesImpl18HeaderElementsUnit new];
    _unit.view = _header;
    [self.window makeKeyAndVisible];
    [_unit viewDidLayoutSubviews];
    // Spotify lays the unit out again now and then, not on every change of the name.
    [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) { [self->_unit viewDidLayoutSubviews]; }];
    [self runChecks];
    return YES;
}

// A new name the way Spotify sets one: attributed text in its own bold font, then the marquee box and the label
// sized to the words again (no wider than the room between the buttons), with nothing laid out.
- (void)name:(NSString *)text {
    _name.attributedText = [[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightBold],
        NSForegroundColorAttributeName: UIColor.whiteColor}];
    UIView *slot = _nameClip.superview;
    CGSize words = [_name.attributedText size];
    CGFloat width = MIN(MAX(ceil(words.width) + 4, 64), slot.bounds.size.width);
    CGFloat height = ceil(words.height) + 4;
    _nameClip.frame = CGRectMake(round((slot.bounds.size.width - width) / 2), round((slot.bounds.size.height - height) / 2), width, height);
    _name.bounds = CGRectMake(0, 0, width, height);
    _name.center = CGPointMake(width / 2, height / 2);
}

static UIView *pillIn(UIView *header) {
    UIView *found = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:header];
    while (queue.count && !found) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (v.class == UIView.class && !v.userInteractionEnabled && v.accessibilityElementsHidden
            && [v.subviews.firstObject isKindOfClass:UIVisualEffectView.class]) found = v;
        [queue addObjectsFromArray:v.subviews];
    }
    return found;
}

- (void)check:(NSString *)step {
    UIView *box = pillIn(_header);
    UIView *glass = box.subviews.firstObject;
    CGSize words = [_name.attributedText size];
    CGRect inLabel = CGRectMake(CGRectGetMidX(_name.bounds) - words.width / 2, CGRectGetMidY(_name.bounds) - words.height / 2,
                                words.width, words.height);
    CGRect text = [_name convertRect:inLabel toView:nil];
    CGRect pill = glass ? [glass convertRect:glass.bounds toView:nil] : CGRectNull;
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    if (!glass || !box.window) [wrong addObject:@"no pill"];
    else {
        CGFloat alpha = 1;
        BOOL hidden = NO;
        for (UIView *v = glass; v; v = v.superview) { alpha *= v.alpha; hidden = hidden || v.hidden; }
        if (hidden || alpha < 0.5) [wrong addObject:[NSString stringWithFormat:@"not shown (alpha %.2f)", alpha]];
        CGFloat off = CGRectGetMidX(pill) - CGRectGetMidX(text);
        if (fabs(off) > 1.5) [wrong addObject:[NSString stringWithFormat:@"%.1f pt off the words' middle", off]];
        if (fabs(CGRectGetMidY(pill) - CGRectGetMidY(text)) > 1.5) [wrong addObject:@"not level with the words"];
        if (pill.size.width < MIN(text.size.width + 20, self.window.bounds.size.width - 120)) [wrong addObject:@"narrower than the words"];
        // Round at both ends: nothing above the glass clips or masks it to a box it does not fit in.
        for (UIView *v = glass.superview; v && v != self.window; v = v.superview) {
            if (!(v.clipsToBounds || v.layer.masksToBounds || v.layer.mask)) continue;
            CGRect inV = [glass convertRect:glass.bounds toView:v];
            if (!CGRectContainsRect(CGRectInset(v.bounds, -0.5, -0.5), inV)) {
                CGRect cut = CGRectIntersection([v convertRect:v.bounds toView:nil], pill);
                [wrong addObject:[NSString stringWithFormat:@"cut flat by its %@ to %@", v == _nameClip ? @"name's box" : NSStringFromClass(v.class),
                                  NSStringFromCGRect(cut)]];
                break;
            }
        }
    }
    _checks++;
    if (wrong.count) _failures++;
    NSLog(@"[harness] check %@: \"%@\" words %@, pill %@ -- %@", step, _name.text, NSStringFromCGRect(text),
          NSStringFromCGRect(pill), wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");
}

- (void)runChecks {
    after(1.5, ^{ [self check:@"1 first name"]; });
    // A shorter name, faded out and in by Spotify around the change.
    after(2.0, ^{
        [UIView animateWithDuration:0.25 animations:^{ self->_name.alpha = 0; } completion:^(BOOL done) {
            [self name:@"English"];
            [UIView animateWithDuration:0.25 animations:^{ self->_name.alpha = 1; }];
        }];
    });
    after(3.2, ^{ [self check:@"2 shorter name, faded"]; });
    // A name longer than the room between the buttons, set inside an animation.
    after(3.5, ^{ [UIView animateWithDuration:0.3 animations:^{ [self name:@"Late Night Drives and Early Morning Coffee"]; }]; });
    after(4.7, ^{ [self check:@"3 long name"]; });
    // Spotify scales the name up with a transform its bounds do not show.
    after(5.0, ^{
        [self name:@"Melancholies"];
        self->_name.transform = CGAffineTransformMakeScale(1.12, 1.12);
    });
    after(6.2, ^{ [self check:@"4 scaled name"]; });
    after(6.5, ^{
        NSLog(@"[harness] header checks: %lu of %lu right -- %@", (unsigned long)(self->_checks - self->_failures),
              (unsigned long)self->_checks, self->_failures ? @"FAIL" : @"PASS");
    });
}

@end

// Before every %ctor, so the redesign's gate reads on.
__attribute__((constructor(101))) static void harnessDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
