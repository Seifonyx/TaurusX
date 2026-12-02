#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/SpeedPitch.h"
#import "Player.h"

static char kGlassKey, kCloseKey, kMoreKey, kPillKey, kPillViewKey, kGrabberKey, kTopMoreKey;
static __weak UIControl *sg_closeButton;
static __weak UIControl *sg_moreButton;

BOOL SGRPlayerMusicTopOn(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGFlag(SGRKeyPlayerMusicTop, NO); });
    return on;
}

static BOOL headerGlassOn(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGEnabled(SGRKeyPlayerHeaderGlass); });
    return on;
}

void SGRPlayerTriggerMoreMenu(void) {
    UIControl *more = sg_moreButton;
    if ([more respondsToSelector:@selector(sendActionsForControlEvents:)]) {
        [more sendActionsForControlEvents:UIControlEventTouchUpInside];
    }
}

@interface SGRPlayerGrabber : UIControl
@end

@implementation SGRPlayerGrabber {
    UIView *_bar;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityLabel = @"Close";
    _bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 36, 5)];
    _bar.userInteractionEnabled = NO;
    _bar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.38];
    _bar.layer.cornerRadius = 2.5;
    _bar.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_bar];
    [self addTarget:self action:@selector(sgr_close) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _bar.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}

- (void)sgr_close {
    UIControl *close = sg_closeButton;
    if ([close respondsToSelector:@selector(sendActionsForControlEvents:)]) {
        [close sendActionsForControlEvents:UIControlEventTouchUpInside];
    }
}

@end

@interface SGRPlayerTopMore : UIControl
@end

@implementation SGRPlayerTopMore {
    UIImageView *_glyph;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityLabel = @"More";
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    self.layer.cornerRadius = 14;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold];
    _glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:cfg]];
    _glyph.tintColor = UIColor.whiteColor;
    _glyph.contentMode = UIViewContentModeCenter;
    [self addSubview:_glyph];
    [self addTarget:self action:@selector(sgr_open) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _glyph.frame = self.bounds;
}

- (void)sgr_open {
    SGRPlayerTriggerMoreMenu();
}

@end

static BOOL isStrayPlayingSongText(NSString *text) {
    return [text isEqualToString:@"Playing Song"];
}

static void hideLabelAndPill(UILabel *label) {
    if (!label) return;
    UIView *box = objc_getAssociatedObject(label, &kPillViewKey);
    if (box) {
        box.hidden = YES;
        box.alpha = 0;
        box.userInteractionEnabled = NO;
        box.accessibilityElementsHidden = YES;
    }
    label.text = @"";
    label.attributedText = nil;
    label.hidden = YES;
    label.alpha = 0;
    label.accessibilityElementsHidden = YES;
}

static void hideStrayPlayingSongLabels(UIView *host) {
    if (!host) return;
    SGForEachView(host, ^(UIView *view) {
        if (![view isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)view;
        if (isStrayPlayingSongText(label.text)) {
            hideLabelAndPill(label);
        }
    });
}

static void glassInside(UIViewController *unit, NSArray<NSString *> *identifiers, const void **findKeys) {
    UIView *host = unit.viewIfLoaded;
    if (!host) return;
    BOOL glass = headerGlassOn() && !SGRPlayerMusicTopOn();
    NSUInteger found = 0;
    for (NSUInteger i = 0; i < identifiers.count; i++) {
        UIView *button = SGRFindByIdentifier(host, identifiers[i], findKeys[i]);
        if (!button) {
            static NSMutableSet<NSString *> *missing;
            if (!missing) missing = [NSMutableSet set];
            if (![missing containsObject:identifiers[i]]) {
                [missing addObject:identifiers[i]];
                SGLog(@"redesign player: %@ not found in %@, left as Spotify's", identifiers[i], NSStringFromClass(host.class));
            }
            continue;
        }
        if ([identifiers[i] isEqualToString:@"now-playing-minimize-button"] && [button isKindOfClass:UIControl.class]) {
            sg_closeButton = (UIControl *)button;
        }
        if ([identifiers[i] isEqualToString:@"Context menu"]) {
            if ([button isKindOfClass:UIControl.class]) sg_moreButton = (UIControl *)button;
            SGPlayerMenuWatchMoreButton(button);
            SGRPlayerMenuWatchMoreButton(button);
        }
        if (glass) SGRGlassInside(button, &kGlassKey, SGRGlassCircleSize);
        found++;
    }

    if (SGRPlayerMusicTopOn()) {
        for (UIView *sub in host.subviews) {
            if ([sub isKindOfClass:SGRPlayerGrabber.class]) continue;
            SGRSuppress(sub);
        }
        SGRPlayerGrabber *grabber = objc_getAssociatedObject(host, &kGrabberKey);
        if (!grabber) {
            grabber = [[SGRPlayerGrabber alloc] initWithFrame:CGRectMake(0, 0, 64, 32)];
            objc_setAssociatedObject(host, &kGrabberKey, grabber, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (grabber.superview != host) [host addSubview:grabber];
        grabber.center = CGPointMake(CGRectGetMidX(host.bounds), CGRectGetMidY(host.bounds));
        return;
    }

    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    NSString *unitName = NSStringFromClass(unit.class);
    if (![logged containsObject:unitName]) {
        [logged addObject:unitName];
        SGLog(@"redesign player: glass inside %lu of %lu buttons in %@", (unsigned long)found, (unsigned long)identifiers.count, unitName);
    }
}


// The header's context line ("Playing from ...") on a glass pill of its own, so it reads over any cover, the
// sharp artwork of the fill background included. The pill is a passthrough view under the label, sized to
// the text, so Spotify's label keeps its layout and its taps.
static const CGFloat kPillPadX = 16, kPillMinHeight = 34;

// The name, shown or still fading in: on the player's first opening the header lays out while the name is at
// alpha 0, and passed over then, the pill was never made (it came only after leaving Spotify and coming back).
static UILabel *contextLabelIn(UIView *host) {
    __block UILabel *found = nil, *fading = nil;
    SGForEachView(host, ^(UIView *view) {
        if (found || ![view isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)view;
        if (label.hidden || !label.text.length || label.bounds.size.width < 60) return;
        if (isStrayPlayingSongText(label.text)) return;
        if (label.alpha < 0.01) {
            if (!fading) fading = label;
            return;
        }
        found = label;
    });
    return found ?: fading;
}

// The text as the label shows it: Spotify sets the context as attributed text in its own (larger, bolder) font, so
// the label's plain text in its font measured short, and the words ran past the pill's ends. No wider than the
// label, which truncates or scrolls a longer name.
static CGSize shownTextSize(UILabel *label) {
    CGSize size = [label.text sizeWithAttributes:@{NSFontAttributeName: label.font ?: [UIFont systemFontOfSize:14]}];
    NSAttributedString *attributed = label.attributedText;
    if (attributed.length) {
        CGSize drawn = [attributed boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)
                                                options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                                context:nil].size;
        size = CGSizeMake(MAX(size.width, drawn.width), MAX(size.height, drawn.height));
    }
    CGSize fits = [label sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    size = CGSizeMake(MAX(size.width, fits.width), MAX(size.height, fits.height));
    // Not cut to the label's width: the label is a narrow box (about 55 pt) and the name is drawn past its ends.
    return CGSizeMake(ceil(size.width), ceil(size.height));
}

static BOOL cuts(UIView *view) {
    return view.clipsToBounds || view.layer.masksToBounds || view.layer.mask != nil;
}

// The pill's parent: the label's superview, unless that or a view above it (up to the header's own view) clips
// or masks its content to a box the pill does not fit in. The name sits in such a box, sized to the words, so a
// pill put beside the label there was cut off flat at one end and looked shifted off the name (0.60.6.16).
// `pillInWindow` is where the pill belongs; `below` is the view the pill goes under, the one holding the label.
static UIView *pillParent(UILabel *label, UIView *host, CGRect pillInWindow, UIView **below) {
    UIView *parent = label.superview, *under = label;
    for (UIView *view = label.superview; view && view != host; view = view.superview) {
        if (!view.superview) break;
        CGRect inView = [view convertRect:pillInWindow fromView:nil];
        if (cuts(view) && !CGRectContainsRect(CGRectInset(view.bounds, -0.5, -0.5), inView)) {
            parent = view.superview;
            under = view;
        }
    }
    *below = under;
    return parent;
}

static UIView *headerHostOf(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        UIResponder *next = v.nextResponder;
        if ([next isKindOfClass:UIViewController.class] && ((UIViewController *)next).viewIfLoaded == v
            && [NSStringFromClass(next.class) hasSuffix:@"HeaderElementsUnit"]) return v;
    }
    return nil;
}

static void fitPill(UILabel *label, UIView *box) {
    UIView *window = label.window;
    if (!label.superview || !window) return;
    // The words' box as they stand on screen: Spotify scales the label up (a transform, which its bounds and font
    // do not show), so measured in the label's own terms the pill came out smaller than the name.
    CGSize text = shownTextSize(label);
    CGRect inLabel = CGRectMake(CGRectGetMidX(label.bounds) - text.width / 2, CGRectGetMidY(label.bounds) - text.height / 2,
                                text.width, text.height);
    CGRect shown = [label convertRect:inLabel toView:nil];
    // Capped by the screen, not the label's superview: that is a narrow box (about 60 pt) the name spills out of,
    // and capped by it the pill stayed smaller than any name longer than a word.
    CGFloat screen = window.bounds.size.width;
    CGFloat width = MIN(ceil(shown.size.width) + 2 * kPillPadX, MAX(screen - 120, 0));
    CGFloat height = MAX(kPillMinHeight, ceil(shown.size.height) + 14);
    // Centred where the name is: in the middle of the screen, between the close and ⋯ buttons. The label's own box
    // sits left of that (measured on device: 19 pt), so centred on it the pill sat off to the left.
    CGRect pill = CGRectMake(CGRectGetMidX(window.bounds) - width / 2, CGRectGetMidY(shown) - height / 2, width, height);

    UIView *below = nil;
    UIView *parent = pillParent(label, headerHostOf(label), pill, &below);
    if (!parent) return;
    if (box.superview != parent || [parent.subviews indexOfObject:box] > [parent.subviews indexOfObject:below]) {
        [parent insertSubview:box belowSubview:below];
    }
    // Set outside any animation Spotify has open: the glass sliding or growing from the last name's place drew a
    // capsule out of step with its own frame for the length of the move.
    [UIView performWithoutAnimation:^{
        CGRect frame = [parent convertRect:pill fromView:nil];
        CGSize size = CGSizeMake(round(frame.size.width), round(frame.size.height));
        if (!CGSizeEqualToSize(box.bounds.size, size)) box.bounds = CGRectMake(0, 0, size.width, size.height);
        box.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        SGRGlassCapsuleInside(box, &kPillKey, box.bounds.size, NO);
    }];
}

static NSUInteger sg_pillTries;   // looks again for a name not there yet, reset once one is

static void pillBehindContext(UIViewController *unit) {
    UIView *host = unit.viewIfLoaded;
    if (!host) return;
    hideStrayPlayingSongLabels(host);
    UILabel *label = contextLabelIn(host);
    UIView *box = label ? objc_getAssociatedObject(label, &kPillViewKey) : nil;
    if (!label || !label.superview) {
        box.hidden = YES;
        // The name comes a moment after the header's first layout: looked for again a few times, not left to the
        // next layout, which may not come until the player is opened again.
        if (sg_pillTries++ < 8) {
            __weak UIViewController *weakUnit = unit;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIViewController *again = weakUnit;
                if (again) pillBehindContext(again);
            });
        }
        return;
    }
    sg_pillTries = 0;
    if (!box) {
        box = [UIView new];
        box.userInteractionEnabled = NO;
        box.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(label, &kPillViewKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    fitPill(label, box);
    // Shown with the label, here only: a new name is set while Spotify has the label faded out, and taking its
    // alpha then left the pill invisible.
    box.hidden = label.hidden;
    box.alpha = label.alpha;
}

// A new context (another album or playlist) can come without the header laying out again: the pill follows the
// label's own text and size.
%hook UILabel
- (void)setText:(NSString *)text {
    %orig;
    UIView *box = objc_getAssociatedObject(self, &kPillViewKey);
    if (box) fitPill(self, box);
}

- (void)setAttributedText:(NSAttributedString *)text {
    %orig;
    UIView *box = objc_getAssociatedObject(self, &kPillViewKey);
    if (box) fitPill(self, box);
}

// Faded and shown with the name, inside the same animation: Spotify fades it in after the header has laid out,
// and the pill, left at the alpha it had then, stayed invisible.
- (void)setAlpha:(CGFloat)alpha {
    %orig;
    UIView *box = objc_getAssociatedObject(self, &kPillViewKey);
    if (box) box.alpha = alpha;
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    UIView *box = objc_getAssociatedObject(self, &kPillViewKey);
    if (box) box.hidden = hidden;
}

- (void)setTransform:(CGAffineTransform)transform {
    %orig;
    UIView *box = objc_getAssociatedObject(self, &kPillViewKey);
    if (box) fitPill(self, box);
}

// Resized or moved for a new name with no layout of the header after it: the pill follows the label's own box.
- (void)setBounds:(CGRect)bounds {
    %orig;
    UIView *box = objc_getAssociatedObject(self, &kPillViewKey);
    if (box) fitPill(self, box);
}

- (void)setCenter:(CGPoint)center {
    %orig;
    UIView *box = objc_getAssociatedObject(self, &kPillViewKey);
    if (box) fitPill(self, box);
}
%end

%hook _TtC20NowPlaying_ModesImpl18HeaderElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    static const void *keys[] = {&kCloseKey, &kMoreKey};
    glassInside((UIViewController *)self, @[@"now-playing-minimize-button", @"Context menu"], keys);
    if (headerGlassOn() && !SGRPlayerMusicTopOn()) pillBehindContext((UIViewController *)self);
}
%end

// Room for the pill: the buttons of the row it stands in move together. Worked out one at a time by where each
// stands, the add button was shifted and the ban button a radio or a mix puts beside it -- not past the
// threshold itself -- was left behind, and the two landed on each other.
static void makeRoomForPill(UIView *host, UIView *more, CGFloat rightEdge) {
    __block UIView *inTheWay = nil;
    __block CGFloat rightmost = 0;
    SGForEachView(host, ^(UIView *view) {
        if (view == more || view.superview == more) return;
        if (![view isKindOfClass:UIControl.class] || view.bounds.size.width > 56) return;
        CGRect inHost = [view convertRect:view.bounds toView:host];
        if (CGRectGetMaxX(inHost) <= rightEdge - 34 || CGRectGetMaxX(inHost) <= rightmost) return;
        inTheWay = view;
        rightmost = CGRectGetMaxX(inHost);
    });
    if (!inTheWay) return;
    CGFloat rowMiddle = CGRectGetMidY([inTheWay convertRect:inTheWay.bounds toView:host]);
    CGAffineTransform shift = CGAffineTransformMakeTranslation(-36, 0);
    SGForEachView(host, ^(UIView *view) {
        if (view == more || view.superview == more) return;
        if (![view isKindOfClass:UIControl.class] || view.bounds.size.width > 56) return;
        CGRect inHost = [view convertRect:view.bounds toView:host];
        if (fabs(CGRectGetMidY(inHost) - rowMiddle) > 20) return;
        UIView *moved = view.superview && view.superview != host && view.superview.bounds.size.width <= 60 ? view.superview : view;
        if (!CGAffineTransformEqualToTransform(moved.transform, shift)) moved.transform = shift;
    });
}

%hook _TtC20NowPlaying_ModesImpl23InformationElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    if (!SGRPlayerMusicTopOn()) return;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host || host.bounds.size.width < 120) return;
    SGRPlayerTopMore *more = objc_getAssociatedObject(host, &kTopMoreKey);
    if (!more) {
        more = [[SGRPlayerTopMore alloc] initWithFrame:CGRectMake(0, 0, 28, 28)];
        objc_setAssociatedObject(host, &kTopMoreKey, more, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (more.superview != host) [host addSubview:more];
    CGFloat rightEdge = host.bounds.size.width - 24;
    more.frame = CGRectMake(rightEdge - 28, round((host.bounds.size.height - 28) / 2), 28, 28);
    makeRoomForPill(host, more, rightEdge);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC20NowPlaying_ModesImpl18HeaderElementsUnit",
        @"_TtC20NowPlaying_ModesImpl23InformationElementsUnit",
    ]);
}
