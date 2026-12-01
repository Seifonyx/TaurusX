// A cover the mod puts in Spotify's image view (Shared/LocalFiles/CoverPlaceholder.x). Encore's image view holds the
// picture's UIImageView and a PlaceholderView beside it, shown over the picture while Spotify's loading has nothing;
// the mod's cover for a local file was under it (the player flashed the cover, then showed the grey placeholder).
// Stand-ins of both classes are made before the tweak's hooks go in, under Spotify's names. Checks:
//   1 the mod's cover set: the placeholder is hidden
//   2 Spotify's own picture set again: the placeholder is back as Spotify had it
//   3 a placeholder added after the cover is hidden too; one outside Encore's image view is left alone
//   4 a view of another kind (the player's ElementView): the cover brought over what Spotify drew above it, and its
//     placeholder hidden
//   5 a list row that sizes itself from its picture (an image view with no size of its own in a stack): with the
//     cover drawn at the artwork's size it stays 48 pt tall (the full cover made the row hundreds of points tall)
//   6 the cover over a box whose picture view Spotify has not made yet: on top of what is there, filling it, on top
//     again after Spotify adds a view, not put in itself, and gone when there is no cover
//   7 the next song has no cover of the mod's: its overlay goes, the marked cover leaves its image view, the
//     placeholder it hid shows again, and a picture of Spotify's beside it is left as it was
//   8 the now playing bar as the phone had it: the cover on the artwork only, never the play button's pictures or the
//     progress bar's; one an older build left on the play button taken off; gone for the next song without one
//   9 Spotify hides the bar's picture (alpha 0) and adds its placeholder after the cover went on: the cover is over
//     Encore's image view, not inside the hidden picture, and stays on top
// The log ends with "coverplaceholder checks: n of 9 right -- PASS".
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

// The mod's cover overlay (SGCoverOverlay) directly in `view`, if any.
static UIView *overlayOn(UIView *view) {
    for (UIView *sub in view.subviews)
        if ([NSStringFromClass(sub.class) isEqualToString:@"SGCoverOverlay"]) return sub;
    return nil;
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

    // 4
    Class element = objc_allocateClassPair(UIView.class, "_TtGC13Element_UIKit11ElementViewHarness", 0);
    objc_registerClassPair(element);
    Class elementPlaceholder = objc_allocateClassPair(UIView.class, "_TtC13Element_UIKit20ImagePlaceholderLayerView", 0);
    objc_registerClassPair(elementPlaceholder);
    UIView *tilt = [[UIView alloc] initWithFrame:CGRectMake(20, 520, 200, 200)];
    UIView *box = [[element alloc] initWithFrame:tilt.bounds];
    UIImageView *art = [[UIImageView alloc] initWithFrame:box.bounds];
    UIView *drawnOver = [[elementPlaceholder alloc] initWithFrame:box.bounds];
    [box addSubview:art];
    [box addSubview:drawnOver];
    [tilt addSubview:box];
    [root addSubview:tilt];
    art.image = cover;
    SGShowMarkedCover(art, tilt);
    BOOL front = box.subviews.lastObject == art && drawnOver.alpha == 0;
    UIImageView *plain = [[UIImageView alloc] initWithFrame:box.bounds];
    UIView *other = [[UIView alloc] initWithFrame:box.bounds];
    [box addSubview:plain];
    [box addSubview:other];
    plain.image = spotify;
    SGShowMarkedCover(plain, tilt);
    BOOL untouched = box.subviews.lastObject == other;
    checks++;
    if (!front || !untouched) failures++;
    NSLog(@"[harness] check 4 another view: cover in front %d, placeholder alpha %.0f, Spotify's own picture left %d -- %@",
          box.subviews.lastObject == art || box.subviews[box.subviews.count - 3] == art, drawnOver.alpha, untouched,
          front && untouched ? @"ok" : @"WRONG");

    // 5
    UIGraphicsImageRendererFormat *big = [UIGraphicsImageRendererFormat preferredFormat];
    big.scale = 1;
    UIImage *full = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1200, 1200) format:big] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.purpleColor setFill];
        UIRectFill(CGRectMake(0, 0, 1200, 1200));
    }];
    UIImage *thumb = SGMarkedCoverSized(full, CGSizeMake(48, 48));
    CGFloat (^rowHeight)(UIImage *) = ^CGFloat(UIImage *picture) {
        UIImageView *art = [[UIImageView alloc] initWithImage:picture];
        art.contentMode = UIViewContentModeScaleAspectFill;
        UILabel *title = [UILabel new];
        title.text = @"Death Metal";
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[art, title]];
        row.alignment = UIStackViewAlignmentCenter;
        row.spacing = 12;
        [art.widthAnchor constraintEqualToConstant:48].active = YES;
        return [row systemLayoutSizeFittingSize:UILayoutFittingCompressedSize].height;
    };
    CGFloat sized = rowHeight(thumb), whole = rowHeight(full);
    BOOL kept = fabs(sized - 48) < 0.5 && SGIsMarkedCover(thumb) && thumb == SGMarkedCoverSized(full, CGSizeMake(48, 48));
    checks++;
    if (!kept) failures++;
    NSLog(@"[harness] check 5 a self-sizing row: %.0f pt tall with the sized cover (the full one: %.0f pt) -- %@", sized, whole,
          kept ? @"ok" : @"WRONG");

    // 6
    UIView *coverBox = [[UIView alloc] initWithFrame:CGRectMake(20, 600, 300, 300)];
    coverBox.layer.cornerRadius = 12;
    [coverBox addSubview:[[UIView alloc] initWithFrame:coverBox.bounds]];
    [root addSubview:coverBox];
    SGOverlayCover(coverBox, cover);
    UIImageView *overlay = (UIImageView *)coverBox.subviews.lastObject;
    BOOL placed = [overlay isKindOfClass:UIImageView.class] && overlay.image == cover && CGRectEqualToRect(overlay.frame, coverBox.bounds)
        && overlay.layer.cornerRadius == 12;
    [coverBox addSubview:[[UIView alloc] initWithFrame:coverBox.bounds]];
    SGOverlayCover(coverBox, cover);
    BOOL onTop = coverBox.subviews.lastObject == overlay;
    SGOverlayCover(overlay, cover);
    BOOL notNested = overlay.subviews.count == 0;
    SGOverlayCover(coverBox, nil);
    BOOL gone = overlay.superview == nil;
    BOOL overlaid = placed && onTop && notNested && gone;
    checks++;
    if (!overlaid) failures++;
    NSLog(@"[harness] check 6 the cover over an empty box: placed %d, on top again %d, not in itself %d, gone without a cover %d -- %@",
          placed, onTop, notNested, gone, overlaid ? @"ok" : @"WRONG");

    // 7
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(20, 300, 374, 64)];
    UIView *cardArt = [[element alloc] initWithFrame:CGRectMake(8, 8, 48, 48)];
    UIImageView *artImage = [[UIImageView alloc] initWithFrame:cardArt.bounds];
    UIView *artPlaceholder = [[elementPlaceholder alloc] initWithFrame:cardArt.bounds];
    [cardArt addSubview:artImage];
    [cardArt addSubview:artPlaceholder];
    UIImageView *button = [[UIImageView alloc] initWithFrame:CGRectMake(320, 14, 36, 36)];
    button.image = spotify;
    [card addSubview:cardArt];
    [card addSubview:button];
    [root addSubview:card];
    artImage.image = cover;
    SGShowMarkedCover(artImage, card);
    SGOverlayCover(artImage, cover);
    SGUnshowMarkedCovers(card);
    BOOL overlayGone = artImage.subviews.count == 0;
    BOOL cleared = artImage.image == nil && artPlaceholder.alpha == 1 && button.image == spotify && button.subviews.count == 0;
    checks++;
    if (!overlayGone || !cleared) failures++;
    NSLog(@"[harness] check 7 the next song without a cover: overlay gone %d, cover out %d, placeholder back %.0f, Spotify's picture kept %d -- %@",
          overlayGone, artImage.image == nil, artPlaceholder.alpha, button.image == spotify, overlayGone && cleared ? @"ok" : @"WRONG");

    // 8 The now playing bar as the phone's screen dump had it (30 November, 21:54): the artwork in Encore's image view
    // inside the ImageDataElementInput element, the play button (SPTNowPlayingPlayButton) with its 73 pt glow ring
    // picture and its 44 pt button picture, and the progress bar's 356x7 tracks.
    Class dataElement = objc_allocateClassPair(UIView.class,
        "_TtGC13Element_UIKit11ElementViewV22NowPlaying_ElementsAPI21ImageDataElementInputP_P__", 0);
    objc_registerClassPair(dataElement);
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(8, 700, 374, 64)];
    bar.accessibilityIdentifier = @"now-playing-bar-content";
    UIView *barArtBox = [[UIView alloc] initWithFrame:CGRectMake(8, 8, 48, 48)];
    barArtBox.layer.cornerRadius = 24;
    UIView *barElement = [[dataElement alloc] initWithFrame:barArtBox.bounds];
    UIView *barEncore = [[sg_encore alloc] initWithFrame:barArtBox.bounds];
    barEncore.accessibilityIdentifier = @"Encore.ImageView";
    UIImageView *barArt = [[UIImageView alloc] initWithFrame:barEncore.bounds];
    UIView *barPlaceholder = [[sg_placeholder alloc] initWithFrame:barEncore.bounds];
    [barEncore addSubview:barArt];
    [barEncore addSubview:barPlaceholder];
    [barElement addSubview:barEncore];
    [barArtBox addSubview:barElement];
    [bar addSubview:barArtBox];
    UIView *play = [[UIView alloc] initWithFrame:CGRectMake(266, 10, 44, 44)];
    play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    play.layer.cornerRadius = 22;
    UIView *ring = [[UIView alloc] initWithFrame:CGRectMake(-14.67, -14.67, 73.33, 73.33)];
    UIImageView *ringImage = [[UIImageView alloc] initWithFrame:ring.bounds];
    UIImage *ringPicture = picture(UIColor.blueColor), *buttonPicture = picture(UIColor.whiteColor);
    ringImage.image = ringPicture;
    [ring addSubview:ringImage];
    UIImageView *buttonImage = [[UIImageView alloc] initWithFrame:play.bounds];
    buttonImage.layer.cornerRadius = 22;
    buttonImage.image = buttonPicture;
    [play addSubview:ring];
    [play addSubview:buttonImage];
    [bar addSubview:play];
    UIView *slider = [[UIView alloc] initWithFrame:CGRectMake(8, 57, 358, 7)];
    slider.accessibilityIdentifier = @"SPTNowPlayingSliderV2";
    UIImageView *track = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 356, 7)];
    [slider addSubview:track];
    [bar addSubview:slider];
    [root addSubview:bar];

    // a Death Metal: the cover on the artwork, nowhere else
    NSUInteger removedA = 0;
    NSUInteger shownA = SGShowCoverInBar(bar, cover, &removedA);
    BOOL artShows = SGIsMarkedCover(barArt.image) && overlayOn(barEncore) == barEncore.subviews.lastObject && overlayOn(barEncore)
        && !overlayOn(barArt) && barPlaceholder.alpha == 0;
    BOOL buttonsKept = ringImage.image == ringPicture && buttonImage.image == buttonPicture && ringImage.subviews.count == 0
        && buttonImage.subviews.count == 0 && track.subviews.count == 0 && track.image == nil;
    // b what an older build left: the cover on the play button's pictures; the next restyle takes it off them
    ringImage.image = SGMarkedCover(cover);
    SGOverlayCover(buttonImage, cover);
    NSUInteger removedB = 0;
    SGShowCoverInBar(bar, cover, &removedB);
    BOOL staleOff = removedB == 2 && buttonImage.subviews.count == 0 && !SGIsMarkedCover(ringImage.image) && SGIsMarkedCover(barArt.image);
    // c the next song has none, and the bar is restyled from another view than before: it comes off all the same
    NSUInteger removedC = 0;
    SGShowCoverInBar(play, nil, &removedC);
    BOOL nextClear = !overlayOn(barArt) && !overlayOn(barEncore) && barArt.image == nil && barPlaceholder.alpha == 1 && buttonImage.image == buttonPicture
        && removedC >= 1;
    checks++;
    BOOL barRight = shownA == 1 && artShows && buttonsKept && staleOff && nextClear;
    if (!barRight) failures++;
    NSLog(@"[harness] check 8 the bar: cover on %lu picture(s) (1), artwork shows it %d, play button and progress bar kept %d, "
          @"left-over cover off the play button %d (%lu taken off), next song without one clear %d -- %@",
          (unsigned long)shownA, artShows, buttonsKept, staleOff, (unsigned long)removedB, nextClear, barRight ? @"ok" : @"WRONG");

    // 9 Death Metal again; then Spotify, its own loading empty, hides the picture and adds its placeholder after.
    SGShowCoverInBar(bar, cover, NULL);
    barArt.alpha = 0;
    UIView *latePlaceholder = [[sg_placeholder alloc] initWithFrame:barEncore.bounds];
    [barEncore addSubview:latePlaceholder];
    UIView *barOverlay = overlayOn(barEncore);
    BOOL stillShown = barOverlay && barEncore.subviews.lastObject == barOverlay && barOverlay.alpha == 1 && !barOverlay.hidden;
    checks++;
    if (!stillShown) failures++;
    NSLog(@"[harness] check 9 Spotify hides the picture and adds its placeholder: cover over Encore's image view %d, on top %d -- %@",
          barOverlay != nil, barEncore.subviews.lastObject == barOverlay, stillShown ? @"ok" : @"WRONG");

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
