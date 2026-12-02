#import "SGPageStyle.h"
#import "Core/SGCore.h"

static UIFont *sg_titleFont, *sg_subtitleFont;

// TaurusX's look: the system's own type at reading sizes (rows 16, notes 13), quiet greys, monochrome line icons.
// Spotify's 13pt list fonts are no longer taken over (SGAdoptFonts only notes them).
UIColor *SGGrey(void) { return [UIColor colorWithRed:0x8E / 255.0 green:0x8E / 255.0 blue:0x96 / 255.0 alpha:1]; }
UIColor *SGIconColor(void) { return [UIColor colorWithRed:0xD1 / 255.0 green:0xD1 / 255.0 blue:0xD6 / 255.0 alpha:1]; }
UIColor *SGChevronColor(void) { return [UIColor colorWithRed:0x5A / 255.0 green:0x5A / 255.0 blue:0x62 / 255.0 alpha:1]; }
UIFont *SGTitleFont(void) { return [UIFont systemFontOfSize:16 weight:UIFontWeightMedium]; }
UIFont *SGSubtitleFont(void) { return [UIFont systemFontOfSize:13]; }

UIImageView *SGSymbolView(NSString *name, CGFloat size, UIImageSymbolWeight weight, CGFloat box) {
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
    UIImageView *view = [[UIImageView alloc] initWithImage:image];
    view.tintColor = UIColor.whiteColor;
    view.contentMode = UIViewContentModeCenter;
    view.frame = CGRectMake(0, 0, box, box);
    return view;
}

// A grey note in a wrapper view, for the table header and footer.
UIView *SGNote(NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGSubtitleFont();
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    UIView *wrapper = [UIView new];
    [wrapper addSubview:label];
    return wrapper;
}

void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom) {
    UILabel *label = wrapper.subviews.firstObject;
    CGFloat inset = table.layoutMargins.left;
    CGFloat width = table.bounds.size.width - 2 * inset;
    CGFloat height = ceil([label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    label.frame = CGRectMake(inset, top, width, height);
    CGSize size = CGSizeMake(table.bounds.size.width, top + height + bottom);
    if (CGSizeEqualToSize(wrapper.bounds.size, size)) return;
    wrapper.frame = (CGRect){wrapper.frame.origin, size};
    if (wrapper == table.tableHeaderView) table.tableHeaderView = wrapper;
    else table.tableFooterView = wrapper;
}

static CGFloat barsHeight(UIView *view) {
    UIWindow *window = view.window;
    __block CGFloat top = window.bounds.size.height;
    SGForEachView(window, ^(UIView *v) {
        NSString *name = NSStringFromClass(v.class);
        BOOL bar = [name containsString:@"NowPlaying_BarPageImpl"] || [name isEqualToString:@"_TtC23NavigationUI_TabBarImpl10TabBarView"];
        if (!bar || v.hidden || v.alpha == 0 || v.bounds.size.height == 0) return;
        top = MIN(top, SGFrameIn(v, window).origin.y);
    });
    return window.bounds.size.height - top;
}

void SGInsetForBars(UITableView *table) {
    CGFloat bottom = MAX(0, barsHeight(table) - table.safeAreaInsets.bottom);
    if (table.contentInset.bottom == bottom) return;
    UIEdgeInsets inset = table.contentInset;
    inset.bottom = bottom;
    table.contentInset = inset;
    table.verticalScrollIndicatorInsets = inset;
}

static NSString *const kAmoledKey = @"spotifyglass.amoled";
static NSString *const kAccentKey = @"spotifyglass.accent";
static NSString *const kRedesignAccentKey = @"spotifyglass.redesign.accent";

static UIColor *lookAccent(void) {
    NSInteger rgb = SGInt(SGRedesignedUI() ? kRedesignAccentKey : kAccentKey, -1);
    if (rgb < 0 || rgb > 0xFFFFFF) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

UIColor *SGGreen(void) { return lookAccent() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1]; }
UIColor *SGAccentMark(void) { return SGGreen(); }
UIColor *SGOnAccent(void) {
    CGFloat r, g, b, a;
    if (![SGGreen() getRed:&r green:&g blue:&b alpha:&a]) return UIColor.whiteColor;
    CGFloat luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return luma > 0.6 ? UIColor.blackColor : UIColor.whiteColor;
}
UIColor *SGRed(void) { return [UIColor colorWithRed:0xF1 / 255.0 green:0x5E / 255.0 blue:0x6B / 255.0 alpha:1]; }
UIColor *SGDiscordColor(void) { return [UIColor colorWithRed:0x58 / 255.0 green:0x65 / 255.0 blue:0xF2 / 255.0 alpha:1]; }
// A near black page (true black with AMOLED on) and one card grey, a touch cool, on both.
UIColor *SGPageBackground(void) {
    return SGFlag(kAmoledKey, NO) ? UIColor.blackColor
                                  : [UIColor colorWithRed:0x0B / 255.0 green:0x0B / 255.0 blue:0x0E / 255.0 alpha:1];
}
UIColor *SGCardBackground(void) { return [UIColor colorWithRed:0x17 / 255.0 green:0x17 / 255.0 blue:0x1C / 255.0 alpha:1]; }

// A row's leading icon: the symbol alone in one light grey, a thin line weight, centred in a 24pt box so every
// row's title starts at the same place. No tile behind it.
UIImage *SGTileImage(NSString *symbol) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular];
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithTintColor:SGIconColor() renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (!glyph) return nil;
    CGRect box = CGRectMake(0, 0, 24, 24);
    UIImage *centred = [[[UIGraphicsImageRenderer alloc] initWithSize:box.size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGSize size = glyph.size;
        CGFloat scale = MIN(1, MIN(box.size.width / size.width, box.size.height / size.height));
        size = CGSizeMake(size.width * scale, size.height * scale);
        [glyph drawInRect:CGRectMake((box.size.width - size.width) / 2, (box.size.height - size.height) / 2, size.width, size.height)];
    }];
    return [centred imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

const CGFloat SGSectionHeaderHeight = 44;
const CGFloat SGSectionGap = 24;

void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName) {
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = title;
    content.secondaryText = subtitle;
    content.textProperties.font = SGTitleFont();
    content.textProperties.color = color ?: UIColor.whiteColor;
    content.secondaryTextProperties.font = SGSubtitleFont();
    content.secondaryTextProperties.color = SGGrey();
    content.textToSecondaryTextVerticalPadding = 3;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(13, 16, 13, 16);
    if (symbolName) {
        content.image = [UIImage systemImageNamed:symbolName withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]];
        content.imageProperties.tintColor = color ?: SGIconColor();
        content.imageProperties.reservedLayoutSize = CGSizeMake(24, 24);
        content.imageToTextPadding = 14;
    }
    cell.contentConfiguration = content;
    cell.backgroundColor = SGCardBackground();
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
}

UIView *SGSectionHeader(UITableView *table, NSString *title) {
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textColor = SGGrey();
    // Over the card's text, which an inset grouped table starts at its layout margin plus the cell's 16.
    CGFloat inset = (table.style == UITableViewStyleInsetGrouped ? table.layoutMargins.left : 0) + 4;
    label.frame = CGRectMake(inset, 22, table.bounds.size.width - 2 * inset, 16);
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionHeaderHeight)];
    [header addSubview:label];
    return header;
}

static const CGFloat kFooterTop = 8, kFooterBottom = 4;

static CGFloat footerTextHeight(UITableView *table, NSString *text) {
    // An inset grouped table narrows its footers by its side margins, and the label wraps at that width.
    CGFloat inset = table.style == UITableViewStyleInsetGrouped ? table.layoutMargins.left + table.layoutMargins.right : 0;
    CGFloat width = MAX(table.bounds.size.width - inset - 32, 100);
    return ceil([text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                   options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: SGSubtitleFont()}
                                   context:nil].size.height);
}

UIView *SGSectionFooter(UITableView *table, NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGSubtitleFont();
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    label.frame = CGRectMake(16, kFooterTop, table.bounds.size.width - 32, footerTextHeight(table, text));
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionFooterHeight(table, text))];
    [footer addSubview:label];
    return footer;
}

CGFloat SGSectionFooterHeight(UITableView *table, NSString *text) {
    return kFooterTop + footerTextHeight(table, text) + kFooterBottom;
}

UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) {
    return [table dequeueReusableCellWithIdentifier:identifier]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
}

static CGFloat brightness(UIColor *color) {
    CGFloat white = 0;
    [color getWhite:&white alpha:NULL];
    return white;
}

// Spotify's list labels carry its typeface: 13pt titles and 11pt grey subtitles.
void SGAdoptFonts(UIView *list, UIView *row) {
    if (sg_titleFont && sg_subtitleFont) return;
    SGForEachView(list, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || SGIsInside(v, row)) return;
        UILabel *label = (UILabel *)v;
        if (label.text.length < 2) return;
        CGFloat size = label.font.pointSize, white = brightness(label.textColor);
        if (size == 13 && !sg_titleFont) sg_titleFont = label.font;
        if (size == 11 && !sg_subtitleFont && white > 0.3 && white < 0.95) sg_subtitleFont = label.font;
    });
}

UIViewController *SGTopController(void) {
    UIViewController *top = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden) continue;
            if (!top || window.isKeyWindow) top = window.rootViewController;
        }
    }
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

NSString *const SGRepoURL = @"https://github.com/samj-exe/taurus";
NSString *const SGDiscordURL = @"https://discord.gg/NsY79sGXny";

void SGOpenURL(NSString *url) {
    NSURL *target = url ? [NSURL URLWithString:url] : nil;
    if (!target) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil];
    });
}

void SGPresentDark(UIViewController *vc) {
    if (vc) vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
}

#pragma mark - Spotify's own settings rows

// TaurusX's section on Spotify's Settings page is drawn as Spotify's rows are (asked on 2 December: "make both Spotify
// settings and Taurus' go with each other and not look like they are two different pages or apps"). From the phone's
// dump that day: a row's title 20pt white and its second line 17pt #B3B3B3 in Spotify's own font, a plain white 24pt
// icon 12pt from the edge, the text 12pt after it, a chevron at the right, no card and no lines between rows.
static UIFont *sg_spotifyTitle, *sg_spotifySubtitle;
const CGFloat SGSpotifySectionHeaderHeight = 60;

UIFont *SGSpotifyTitleFont(void) { return sg_spotifyTitle ?: [UIFont systemFontOfSize:17 weight:UIFontWeightMedium]; }
UIFont *SGSpotifySubtitleFont(void) { return sg_spotifySubtitle ?: [UIFont systemFontOfSize:15]; }
UIColor *SGSpotifyGrey(void) { return [UIColor colorWithRed:0xB3 / 255.0 green:0xB3 / 255.0 blue:0xB3 / 255.0 alpha:1]; }

static UIFont *boldOf(UIFont *font, CGFloat size) {
    UIFontDescriptor *bold = [font.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
    return bold ? [UIFont fontWithDescriptor:bold size:size] : [font fontWithSize:size];
}

UIFont *SGSpotifyHeadingFont(void) {
    UIFont *title = SGSpotifyTitleFont();
    return boldOf(title, round(title.pointSize * 1.15));
}

// The size most of the list's labels of a kind use, and its font: a title is white, a second line Spotify's grey.
static UIFont *commonest(NSArray<UIFont *> *fonts) {
    NSCountedSet<NSNumber *> *sizes = [NSCountedSet set];
    for (UIFont *font in fonts) [sizes addObject:@(font.pointSize)];
    NSNumber *best = nil;
    for (NSNumber *size in sizes) if (!best || [sizes countForObject:size] > [sizes countForObject:best]) best = size;
    for (UIFont *font in fonts) if (best && font.pointSize == best.doubleValue) return font;
    return nil;
}

BOOL SGSpotifyLookFrom(UIView *list, UIView *exclude) {
    if (sg_spotifyTitle && sg_spotifySubtitle) return NO;
    NSMutableArray<UIFont *> *titles = [NSMutableArray array], *subtitles = [NSMutableArray array];
    SGForEachView(list, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || (exclude && SGIsInside(v, exclude))) return;
        UILabel *label = (UILabel *)v;
        if (label.text.length < 2 || label.hidden || !label.font) return;
        CGFloat size = label.font.pointSize, white = brightness(label.textColor);
        if (white > 0.95 && size >= 15 && size <= 30) [titles addObject:label.font];
        else if (white > 0.62 && white < 0.78 && size >= 12 && size <= 24) [subtitles addObject:label.font];
    });
    UIFont *title = commonest(titles), *subtitle = commonest(subtitles);
    if (!title || !subtitle) return NO;
    sg_spotifyTitle = title;
    sg_spotifySubtitle = subtitle;
    SGLog(@"settings: Spotify's rows use %@ %.0f and %@ %.0f", title.fontName, title.pointSize, subtitle.fontName, subtitle.pointSize);
    return YES;
}

void SGSpotifyStyleCell(UITableViewCell *cell) {
    if (![cell.contentConfiguration isKindOfClass:UIListContentConfiguration.class]) return;
    UIListContentConfiguration *content = [(UIListContentConfiguration *)cell.contentConfiguration copy];
    content.textProperties.font = SGSpotifyTitleFont();
    content.secondaryTextProperties.font = SGSpotifySubtitleFont();
    // A warning row keeps its own colour; the rest take Spotify's grey.
    if ([content.secondaryTextProperties.color isEqual:SGGrey()]) content.secondaryTextProperties.color = SGSpotifyGrey();
    content.textToSecondaryTextVerticalPadding = 4;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(16, 12, 16, 12);
    content.axesPreservingSuperviewLayoutMargins = 0; // else the table's 16pt side margin wins over our 12
    if (content.image) {
        content.imageProperties.reservedLayoutSize = CGSizeMake(24, 24);
        content.imageToTextPadding = 12;
    }
    cell.contentConfiguration = content;
    cell.backgroundColor = UIColor.clearColor;
}

// Drawn centred in a 24pt box, as Spotify's are: a wide symbol (forward's two arrows) would otherwise push its
// row's text past where every other row's starts (52 against 48 in harness/spotifyrows, 2 December).
UIImage *SGSpotifyIcon(NSString *symbol) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithTintColor:UIColor.blackColor
                                                                                       renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (!glyph) return nil;
    CGRect box = CGRectMake(0, 0, 24, 24);
    UIImage *centred = [[[UIGraphicsImageRenderer alloc] initWithSize:box.size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGSize size = glyph.size;
        CGFloat scale = MIN(1, MIN(box.size.width / size.width, box.size.height / size.height));
        size = CGSizeMake(size.width * scale, size.height * scale);
        [glyph drawInRect:CGRectMake((box.size.width - size.width) / 2, (box.size.height - size.height) / 2, size.width, size.height)];
    }];
    return [centred imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

UIView *SGSpotifySectionHeader(UITableView *table, NSString *title) {
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = SGSpotifyHeadingFont();
    label.textColor = UIColor.whiteColor;
    label.accessibilityTraits = UIAccessibilityTraitHeader;
    CGFloat height = ceil(label.font.lineHeight);
    label.frame = CGRectMake(12, SGSpotifySectionHeaderHeight - height - 8, table.bounds.size.width - 24, height);
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSpotifySectionHeaderHeight)];
    [header addSubview:label];
    return header;
}
