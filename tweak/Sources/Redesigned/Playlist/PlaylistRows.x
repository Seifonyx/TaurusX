#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Playlist.h"
#import "Shared/LocalFiles/LocalFiles.h"

// Under the text rather than the whole row, as the Music app draws it; the trailing end clears the page margin.
static const CGFloat kHairline = 0.5, kHairlineGap = 12;

static char kRowKey, kArtKey, kSubtitleKey, kLineKey, kToolbarKey, kTitleKey;

static UIView *identified(UIView *root, NSString *identifier, const void *cacheKey) {
    return SGRFindByIdentifier(root, identifier, cacheKey);
}

static void clearSurface(UIView *view) {
    UIColor *color = view.backgroundColor;
    if (color && SGIsBaseSurface(color.CGColor)) view.backgroundColor = UIColor.clearColor;
}

static void applyHairline(UIView *row, CGFloat leading) {
    CALayer *line = objc_getAssociatedObject(row, &kLineKey);
    if (!line) {
        line = [CALayer layer];
        line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
        line.zPosition = 1;
        objc_setAssociatedObject(row, &kLineKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (line.superlayer != row.layer) [row.layer addSublayer:line];
    CGRect bounds = row.bounds;
    CGRect frame = CGRectMake(leading, bounds.size.height - kHairline,
                              MAX(0, bounds.size.width - leading - SGRSideMargin), kHairline);
    if (CGRectEqualToRect(line.frame, frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    line.frame = frame;
    [CATransaction commit];
}

// A local file's row shows Spotify's placeholder: the file has no picture in it, and Spotify's list does not ask the mod
// for the one set in Edit info (the player and the lock screen do). The row's title names the file, so its cover goes in
// the row's artwork while the row shows the placeholder or a cover of ours; Spotify's own pictures are left alone, and
// a reused row that is now another song gives the picture back to Spotify.
static void localCover(UIView *row, UIView *art) {
    UIImageView *image = nil;
    for (UIView *part in art.subviews) {
        if ([part isKindOfClass:UIImageView.class]) {
            image = (UIImageView *)part;
            break;
        }
    }
    if (!image) return;
    BOOL ours = SGIsMarkedCover(image.image);
    // Spotify's own placeholder may be a picture in the view: a glyph, drawn as a template or far smaller than a cover.
    UIImage *shown = image.image;
    CGFloat pixels = MAX(shown.size.width, shown.size.height) * shown.scale;
    BOOL placeholder = !shown || shown.renderingMode == UIImageRenderingModeAlwaysTemplate || pixels < 100;
    if (!ours && !placeholder) return;
    UIView *titleView = identified(row, @"Track.Row.Content.Title", &kTitleKey);
    __block NSString *title = nil;
    SGForEachView(titleView ?: row, ^(UIView *v) {
        if (!title && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) title = ((UILabel *)v).text;
    });
    // Drawn at the artwork's own size: the row sizes itself from its picture, and the full cover made it hundreds of
    // points tall, the cover a strip down its side.
    CGFloat edge = MIN(art.bounds.size.width, art.bounds.size.height);
    CGSize side = edge >= 24 && edge <= 96 ? CGSizeMake(edge, edge) : CGSizeMake(48, 48);
    UIImage *cover = title ? SGMarkedCoverSized(SGLocalFileCoverForRowTitle(title), side) : nil;
    if (cover) {
        if (image.image != cover) image.image = cover;
        image.contentMode = UIViewContentModeScaleAspectFill;
        image.clipsToBounds = YES;
        SGShowMarkedCover(image, art);
    } else if (ours) {
        image.image = nil;
    }
}

static void applyRow(UIView *cell) {
    clearSurface(cell);
    UIView *row = identified(cell, @"Encore.ListRow", &kRowKey);
    if (!row) return;
    clearSurface(row);

    UIView *page = SGRPlaylistPageOf(cell);
    if (SGRRevealWaitsFor(page, SGRRevealList) && SGRRevealShowsText(row)) SGRRevealMark(page, SGRRevealList);

    CGFloat leading = SGRSideMargin + 48 + kHairlineGap;
    UIView *art = identified(row, @"Encore.ImageView", &kArtKey);
    if (art) {
        if (art.layer.cornerRadius != SGRRadiusThumb) {
            art.layer.cornerRadius = SGRRadiusThumb;
            art.layer.cornerCurve = kCACornerCurveContinuous;
            art.clipsToBounds = YES;
        }
        CGRect frame = [row convertRect:art.bounds fromView:art];
        if (frame.size.width > 0) leading = CGRectGetMaxX(frame) + kHairlineGap;
        localCover(row, art);
    }

    UIView *subtitle = identified(row, @"Track.Row.Content.Subtitle", &kSubtitleKey);
    SGForEachView(subtitle, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return;
        for (UIView *p = v; p && p != subtitle; p = p.superview) {
            NSString *ident = p.accessibilityIdentifier;
            if ([ident isEqualToString:@"Components.UI.ExplicitIcon"] ||
                [ident isEqualToString:@"Podcast.Row.MarkAsPlayed.ExplicitIcon"] ||
                [ident isEqualToString:@"Components.UI.19andOverIcon"] ||
                [NSStringFromClass(p.class) hasSuffix:@"ExplicitBadge"]) return;
        }
        UILabel *label = (UILabel *)v;
        if (![label.textColor isEqual:SGRSecondary()]) label.textColor = SGRSecondary();
    });

    applyHairline(row, leading);
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    if (!SGRPlaylistHeaderOf(cell)) return;
    SGRClearCellPaint(cell);
    SGRPlaylistTakeCuration(cell);
    applyRow(cell);
}

- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    if (!SGRFindByIdentifier((UIView *)self, SGRPlaylistCurationIdentifier, &kToolbarKey)) return result;
    result.size = CGSizeMake(result.size.width, 0);
    ((UIView *)self).clipsToBounds = YES;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign playlist: curation pills asked for a height, answered 0"); });
    return result;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell"]);
}
