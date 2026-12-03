#import "BarLyricLine.h"
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Redesigned/Player/PlayerLyricsPeek.h"

static char kLineKey, kArtistAlphaKey, kArtistKey;
static const NSTimeInterval kFade = 0.25;

BOOL SGRBarLyricLineEnabled(void) {
    return SGFlag(SGRKeyBarLyricLine, YES);
}

NSString *SGRBarLyricLineText(NSArray *lines, NSInteger positionMs) {
    if (positionMs < 0) return nil;
    NSString *line = SGRLyricsPeekLine(lines, positionMs);
    return [line isEqualToString:@"♪"] ? nil : line;
}

UILabel *SGRBarLyricLineLabelIn(UIView *card) {
    return card ? objc_getAssociatedObject(card, &kLineKey) : nil;
}

// The artist label's own alpha, as Spotify set it, to give back.
static CGFloat artistAlpha(UILabel *artist) {
    NSNumber *saved = objc_getAssociatedObject(artist, &kArtistAlphaKey);
    return saved ? saved.doubleValue : artist.alpha;
}

static void giveBack(UILabel *label, BOOL animated) {
    UILabel *artist = objc_getAssociatedObject(label, &kArtistKey);
    NSNumber *saved = artist ? objc_getAssociatedObject(artist, &kArtistAlphaKey) : nil;
    void (^change)(void) = ^{
        label.alpha = 0;
        if (saved) artist.alpha = saved.doubleValue;
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) [UIView animateWithDuration:kFade animations:change];
    else change();
    if (artist) objc_setAssociatedObject(artist, &kArtistAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGRBarLyricLineShow(UIView *card, UILabel *artist, NSString *line, BOOL hold) {
    if (!card) return;
    UILabel *label = objc_getAssociatedObject(card, &kLineKey);
    if (!line.length || ![artist isKindOfClass:UILabel.class] || !artist.window || hold) {
        if (label && label.alpha > 0) giveBack(label, !hold);
        return;
    }
    if (!label) {
        label = [UILabel new];
        label.userInteractionEnabled = NO;
        label.isAccessibilityElement = NO;
        label.alpha = 0;
        objc_setAssociatedObject(card, &kLineKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Spotify swaps its label when the song changes: the one given back goes back as it was.
    UILabel *was = objc_getAssociatedObject(label, &kArtistKey);
    if (was && was != artist) {
        NSNumber *saved = objc_getAssociatedObject(was, &kArtistAlphaKey);
        if (saved) was.alpha = saved.doubleValue;
        objc_setAssociatedObject(was, &kArtistAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(label, &kArtistKey, artist, OBJC_ASSOCIATION_ASSIGN);
    if (label.superview != card) [card addSubview:label];
    label.font = artist.font;
    label.textColor = artist.textColor;
    label.textAlignment = artist.textAlignment;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    CGRect frame = [artist convertRect:artist.bounds toView:card];
    // As wide as the title above it may run, not just as the artist's name is.
    UIView *row = artist.superview;
    if (row) {
        CGRect space = [row convertRect:row.bounds toView:card];
        frame.size.width = MAX(frame.size.width, CGRectGetMaxX(space) - frame.origin.x);
    }
    label.frame = frame;
    BOOL changed = ![label.text isEqualToString:line];
    label.text = line;
    if (!objc_getAssociatedObject(artist, &kArtistAlphaKey)) {
        objc_setAssociatedObject(artist, &kArtistAlphaKey, @(artist.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat shown = artistAlpha(artist);
    if (label.alpha >= shown - 0.01 && artist.alpha <= 0.01) {
        if (changed) {
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = UIAccessibilityIsReduceMotionEnabled() ? 0 : kFade;
            [label.layer addAnimation:fade forKey:@"line"];
        }
        return;
    }
    void (^change)(void) = ^{
        label.alpha = shown;
        artist.alpha = 0;
    };
    if (UIAccessibilityIsReduceMotionEnabled()) change();
    else [UIView animateWithDuration:kFade animations:change];
}
