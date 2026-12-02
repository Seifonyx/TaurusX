#import "VSListenPages.h"
#import "VSListen.h"
#import "VSStreamPlayer.h"
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"

// Vesper's look: graphite, white text, and navy as its one colour; sky is the navy that reads on black.
static UIColor *VSSky(void) { return [UIColor colorWithRed:0xA9 / 255.0 green:0xBF / 255.0 blue:0xF0 / 255.0 alpha:1]; }
static UIColor *VSTile(void) { return [UIColor colorWithRed:0x1C / 255.0 green:0x24 / 255.0 blue:0x33 / 255.0 alpha:1]; }

#pragma mark - covers

static NSCache<NSString *, UIImage *> *imageCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 300; });
    return cache;
}

// Sets the view's image once loaded, if the view still wants that link (cells are reused while scrolling).
static void loadImage(NSString *link, UIImageView *view, NSString *placeholderSymbol) {
    view.accessibilityHint = link;
    UIImage *cached = link.length ? [imageCache() objectForKey:link] : nil;
    if (cached) { view.image = cached; view.contentMode = UIViewContentModeScaleAspectFill; return; }
    view.image = [UIImage systemImageNamed:placeholderSymbol
                         withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular]];
    view.contentMode = UIViewContentModeCenter;
    NSURL *url = link.length ? [NSURL URLWithString:link] : nil;
    if (!url || ![url.scheme.lowercaseString hasPrefix:@"http"]) return;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        if (!image) return;
        // Small enough to scroll smoothly: covers come as large as 3000 px.
        CGFloat side = 160;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
        UIImage *small = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGFloat scale = MAX(side / image.size.width, side / image.size.height);
            CGSize size = CGSizeMake(image.size.width * scale, image.size.height * scale);
            [image drawInRect:CGRectMake((side - size.width) / 2, (side - size.height) / 2, size.width, size.height)];
        }];
        [imageCache() setObject:small forKey:link];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![view.accessibilityHint isEqualToString:link]) return;
            view.image = small;
            view.contentMode = UIViewContentModeScaleAspectFill;
        });
    }] resume];
}

static NSString *minutes(NSTimeInterval seconds) {
    NSInteger m = (NSInteger)llround(seconds / 60);
    if (m < 60) return [NSString stringWithFormat:@"%ld min", (long)MAX(1, m)];
    return [NSString stringWithFormat:@"%ld h %ld min", (long)(m / 60), (long)(m % 60)];
}

static NSString *vsClock(NSTimeInterval seconds) {
    NSInteger s = (NSInteger)MAX(0, seconds);
    if (s >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(s / 3600), (long)(s / 60 % 60), (long)(s % 60)];
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(s / 60), (long)(s % 60)];
}

#pragma mark - a row: cover, title, detail, an optional button

@interface VSRowCell : UITableViewCell
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *titleLabel, *detailLabel;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, copy) void (^onButton)(void);
- (void)setButtonSymbol:(NSString *)symbol tint:(UIColor *)tint label:(NSString *)label;
@end

@implementation VSRowCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.selectedBackgroundView = ({ UIView *v = [UIView new]; v.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08]; v; });
    _cover = [UIImageView new];
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = 8;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.backgroundColor = VSTile();
    _cover.tintColor = VSSky();
    _titleLabel = [UILabel new];
    _titleLabel.font = [UIFont systemFontOfSize:17];
    _titleLabel.textColor = UIColor.whiteColor;
    _detailLabel = [UILabel new];
    _detailLabel.font = [UIFont systemFontOfSize:14];
    _detailLabel.textColor = SGGrey();
    _button = [UIButton buttonWithType:UIButtonTypeSystem];
    _button.tintColor = SGGrey();
    [_button addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    UIView *content = self.contentView;
    for (UIView *v in @[_cover, _titleLabel, _detailLabel, _button]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [_cover.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [_cover.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        [_cover.widthAnchor constraintEqualToConstant:56],
        [_cover.heightAnchor constraintEqualToConstant:56],
        [_button.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-8],
        [_button.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        [_button.widthAnchor constraintEqualToConstant:48],
        [_button.heightAnchor constraintEqualToConstant:48],
        [_titleLabel.leadingAnchor constraintEqualToAnchor:_cover.trailingAnchor constant:14],
        [_titleLabel.trailingAnchor constraintEqualToAnchor:_button.leadingAnchor constant:-4],
        [_titleLabel.bottomAnchor constraintEqualToAnchor:content.centerYAnchor constant:-1],
        [_detailLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
        [_detailLabel.trailingAnchor constraintEqualToAnchor:_titleLabel.trailingAnchor],
        [_detailLabel.topAnchor constraintEqualToAnchor:content.centerYAnchor constant:3],
    ]];
    return self;
}
- (void)tapped { if (_onButton) _onButton(); }
- (void)setButtonSymbol:(NSString *)symbol tint:(UIColor *)tint label:(NSString *)label {
    _button.hidden = symbol == nil;
    if (!symbol) return;
    [_button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    _button.tintColor = tint;
    _button.accessibilityLabel = label;
}
@end

#pragma mark - what's playing, at the top of each page

@interface VSNowCell : UITableViewCell
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *titleLabel, *detailLabel, *timeLabel;
@property (nonatomic, strong) UIButton *back, *play, *forward, *close;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
- (void)refresh;
@end

@implementation VSNowCell
- (UIButton *)button:(NSString *)symbol size:(CGFloat)size label:(NSString *)label action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]]
       forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor;
    b.accessibilityLabel = label;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    UIView *card = [UIView new];
    card.backgroundColor = VSTile();
    card.layer.cornerRadius = 16;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    _cover = [UIImageView new];
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = 8;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    _cover.tintColor = VSSky();
    _titleLabel = [UILabel new];
    _titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    _titleLabel.textColor = UIColor.whiteColor;
    _detailLabel = [UILabel new];
    _detailLabel.font = [UIFont systemFontOfSize:13];
    _detailLabel.textColor = VSSky();
    _timeLabel = [UILabel new];
    _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    _timeLabel.textColor = SGGrey();
    _back = [self button:@"gobackward.15" size:18 label:@"Back 15 seconds" action:@selector(backTapped)];
    _play = [self button:@"pause.fill" size:24 label:@"Pause" action:@selector(playTapped)];
    _forward = [self button:@"goforward.30" size:18 label:@"Forward 30 seconds" action:@selector(forwardTapped)];
    _close = [self button:@"xmark" size:14 label:@"Stop" action:@selector(closeTapped)];
    _close.tintColor = SGGrey();
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = UIColor.whiteColor;
    _spinner.hidesWhenStopped = YES;
    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[_back, _play, _forward]];
    buttons.spacing = 6;
    UIView *content = self.contentView;
    [content addSubview:card];
    for (UIView *v in @[card, _cover, _titleLabel, _detailLabel, _timeLabel, buttons, _close, _spinner]) v.translatesAutoresizingMaskIntoConstraints = NO;
    for (UIView *v in @[_cover, _titleLabel, _detailLabel, _timeLabel, buttons, _close, _spinner]) [card addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [card.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [card.topAnchor constraintEqualToAnchor:content.topAnchor constant:8],
        [card.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-8],
        [_cover.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [_cover.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [_cover.widthAnchor constraintEqualToConstant:60],
        [_cover.heightAnchor constraintEqualToConstant:60],
        [_close.topAnchor constraintEqualToAnchor:card.topAnchor constant:4],
        [_close.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-4],
        [_close.widthAnchor constraintEqualToConstant:36],
        [_close.heightAnchor constraintEqualToConstant:36],
        [_titleLabel.leadingAnchor constraintEqualToAnchor:_cover.trailingAnchor constant:12],
        [_titleLabel.trailingAnchor constraintEqualToAnchor:_close.leadingAnchor],
        [_titleLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [_detailLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
        [_detailLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [_detailLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:2],
        [_timeLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
        [_timeLabel.centerYAnchor constraintEqualToAnchor:buttons.centerYAnchor],
        [buttons.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
        [buttons.topAnchor constraintEqualToAnchor:_detailLabel.bottomAnchor constant:4],
        [buttons.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8],
        [_back.widthAnchor constraintEqualToConstant:40], [_forward.widthAnchor constraintEqualToConstant:40],
        [_play.widthAnchor constraintEqualToConstant:44], [buttons.heightAnchor constraintEqualToConstant:40],
        [_spinner.centerXAnchor constraintEqualToAnchor:_play.centerXAnchor],
        [_spinner.centerYAnchor constraintEqualToAnchor:_play.centerYAnchor],
    ]];
    return self;
}

- (void)refresh {
    VSStreamPlayer *p = VSStreamPlayer.shared;
    _titleLabel.text = p.title;
    _detailLabel.text = p.subtitle;
    _back.hidden = _forward.hidden = p.live;
    if (p.live) _timeLabel.text = @"LIVE";
    else _timeLabel.text = p.duration > 0 ? [NSString stringWithFormat:@"%@ / %@", vsClock(p.position), vsClock(p.duration)] : vsClock(p.position);
    BOOL waiting = p.playing && p.loading;
    _play.alpha = waiting ? 0 : 1;
    if (waiting) [_spinner startAnimating]; else [_spinner stopAnimating];
    [_play setImage:[UIImage systemImageNamed:p.playing ? @"pause.fill" : @"play.fill"
                            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold]]
           forState:UIControlStateNormal];
    _play.accessibilityLabel = p.playing ? @"Pause" : @"Play";
    if (p.artwork) { _cover.image = p.artwork; _cover.contentMode = UIViewContentModeScaleAspectFill; }
    else { _cover.image = [UIImage systemImageNamed:p.live ? @"dot.radiowaves.left.and.right" : @"mic.fill"]; _cover.contentMode = UIViewContentModeCenter; }
}
- (void)backTapped { [VSStreamPlayer.shared skipBy:-15]; }
- (void)forwardTapped { [VSStreamPlayer.shared skipBy:30]; }
- (void)playTapped { [VSStreamPlayer.shared toggle]; }
- (void)closeTapped { [VSStreamPlayer.shared stop]; }
@end

#pragma mark - the pages' common part: a search field, the now playing card, sections of rows, a note

typedef NS_ENUM(NSInteger, VSKind) { VSKindStation, VSKindShow, VSKindEpisode };

@interface VSListPage : SGPage <UITextFieldDelegate>
@property (nonatomic, strong) UITextField *search;
@property (nonatomic, copy) NSArray<NSDictionary *> *sections;   // title, items, kind (NSNumber VSKind)
@property (nonatomic, copy) NSString *note;                     // shown when there are no rows: loading, empty, a problem
@property (nonatomic) BOOL wasActive;
- (instancetype)initWithPlaceholder:(NSString *)placeholder;
- (void)rebuild;                    // subclasses: set sections and note
- (void)searchFor:(NSString *)query; // subclasses
- (void)storeChanged;
- (void)open:(NSDictionary *)item kind:(VSKind)kind;   // a row was tapped
- (void)showProblemSoon;
- (NSString *)showArtwork;           // the cover an episode without its own shows
- (BOOL)hasNow;
- (NSInteger)offset;
- (NSDictionary *)itemAt:(NSIndexPath *)path kind:(VSKind *)kind;
- (void)markPlaying:(VSRowCell *)cell at:(NSIndexPath *)path;
@end

@implementation VSListPage {
    NSString *_placeholder;
}

- (instancetype)initWithPlaceholder:(NSString *)placeholder {
    if (!(self = [super initWithStyle:UITableViewStylePlain])) return nil;
    _placeholder = placeholder;
    _sections = @[];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UITableView *table = self.tableView;
    table.backgroundColor = SGPageBackground();
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [table registerClass:VSRowCell.class forCellReuseIdentifier:@"row"];
    [table registerClass:VSNowCell.class forCellReuseIdentifier:@"now"];
    if (_placeholder) {
        UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 60)];
        _search = [[UITextField alloc] initWithFrame:CGRectMake(16, 8, 288, 44)];
        _search.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        _search.attributedPlaceholder = [[NSAttributedString alloc] initWithString:_placeholder
                                                                       attributes:@{NSForegroundColorAttributeName: SGGrey()}];
        _search.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
        _search.textColor = UIColor.whiteColor;
        _search.tintColor = VSSky();
        _search.returnKeyType = UIReturnKeySearch;
        _search.clearButtonMode = UITextFieldViewModeWhileEditing;
        _search.autocorrectionType = UITextAutocorrectionTypeNo;
        _search.delegate = self;
        _search.layer.cornerRadius = 10;
        _search.layer.cornerCurve = kCACornerCurveContinuous;
        UIImageView *glass = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"]];
        glass.tintColor = SGGrey();
        glass.contentMode = UIViewContentModeCenter;
        glass.frame = CGRectMake(0, 0, 36, 44);
        _search.leftView = glass;
        _search.leftViewMode = UITextFieldViewModeAlways;
        [_search addTarget:self action:@selector(searchEdited) forControlEvents:UIControlEventEditingChanged];
        [header addSubview:_search];
        table.tableHeaderView = header;
    }
    _wasActive = VSStreamPlayer.shared.active;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playerChanged)
                                               name:VSStreamPlayerDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(storeChanged)
                                               name:VSListenStoreDidChangeNotification object:nil];
    [self rebuild];
    [table reloadData];
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (void)rebuild {}
- (void)searchFor:(NSString *)query {}
- (void)storeChanged { [self rebuild]; [self.tableView reloadData]; }

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    NSString *query = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (query.length) [self searchFor:query];
    return YES;
}

// Clearing the field brings back the page's own lists.
- (void)searchEdited {
    if (!_search.text.length) { [self searchFor:@""]; }
}

- (void)playerChanged {
    BOOL active = VSStreamPlayer.shared.active;
    if (active != _wasActive) {
        _wasActive = active;
        [self.tableView reloadData];
        return;
    }
    if (!active) return;
    VSNowCell *cell = (VSNowCell *)[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    if ([cell isKindOfClass:VSNowCell.class]) [cell refresh];
    // A row's "playing" mark follows the player.
    for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows) {
        UITableViewCell *row = [self.tableView cellForRowAtIndexPath:path];
        if ([row isKindOfClass:VSRowCell.class]) [self markPlaying:(VSRowCell *)row at:path];
    }
}

- (BOOL)hasNow { return VSStreamPlayer.shared.active; }
- (NSInteger)offset { return self.hasNow ? 1 : 0; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return self.offset + (NSInteger)MAX(_sections.count, 1);
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (self.hasNow && section == 0) return 1;
    NSInteger index = section - self.offset;
    return index < (NSInteger)_sections.count ? (NSInteger)[_sections[(NSUInteger)index][@"items"] count] : 0;
}

- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    return self.hasNow && path.section == 0 ? 124 : 76;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    NSInteger index = section - self.offset;
    if (index < 0 || index >= (NSInteger)_sections.count) return nil;
    NSString *title = _sections[(NSUInteger)index][@"title"];
    return title.length ? SGSectionHeader(table, title) : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    NSInteger index = section - self.offset;
    if (index < 0 || index >= (NSInteger)_sections.count) return 0;
    return [_sections[(NSUInteger)index][@"title"] length] ? 44 : 0;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    if (section != self.offset || !_note.length) return nil;
    UILabel *label = [UILabel new];
    label.text = _note;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:15];
    label.textColor = SGGrey();
    UIView *box = [UIView new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:32],
        [label.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-32],
        [label.topAnchor constraintEqualToAnchor:box.topAnchor constant:24],
    ]];
    return box;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return section == self.offset && _note.length ? 120 : 0;
}

- (NSDictionary *)itemAt:(NSIndexPath *)path kind:(VSKind *)kind {
    NSDictionary *section = _sections[(NSUInteger)(path.section - self.offset)];
    if (kind) *kind = (VSKind)[section[@"kind"] integerValue];
    return section[@"items"][(NSUInteger)path.row];
}

- (void)markPlaying:(VSRowCell *)cell at:(NSIndexPath *)path {
    if (self.hasNow && path.section == 0) return;
    VSKind kind;
    NSDictionary *item = [self itemAt:path kind:&kind];
    VSStreamPlayer *p = VSStreamPlayer.shared;
    BOOL playing = (kind == VSKindStation && [p.station[@"url"] isEqual:item[@"url"]])
                || (kind == VSKindEpisode && [p.episode[@"id"] isEqual:item[@"id"]]);
    cell.titleLabel.textColor = playing ? VSSky() : UIColor.whiteColor;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (self.hasNow && path.section == 0) {
        VSNowCell *now = [table dequeueReusableCellWithIdentifier:@"now" forIndexPath:path];
        [now refresh];
        return now;
    }
    VSRowCell *cell = [table dequeueReusableCellWithIdentifier:@"row" forIndexPath:path];
    VSKind kind;
    NSDictionary *item = [self itemAt:path kind:&kind];
    __weak VSListPage *weak = self;
    if (kind == VSKindStation) {
        cell.titleLabel.text = item[@"name"];
        NSMutableArray *bits = [NSMutableArray array];
        if ([item[@"country"] length]) [bits addObject:item[@"country"]];
        if ([item[@"codec"] length]) [bits addObject:[item[@"bitrate"] integerValue] > 0
            ? [NSString stringWithFormat:@"%@ %ld kbps", item[@"codec"], (long)[item[@"bitrate"] integerValue]] : item[@"codec"]];
        cell.detailLabel.text = [bits componentsJoinedByString:@" · "];
        loadImage(item[@"favicon"], cell.cover, @"dot.radiowaves.left.and.right");
        BOOL favourite = VSIsFavouriteStation(item);
        [cell setButtonSymbol:favourite ? @"star.fill" : @"star" tint:favourite ? VSSky() : SGGrey()
                        label:favourite ? @"Remove from favourites" : @"Add to favourites"];
        cell.onButton = ^{ VSSetFavouriteStation(item, !VSIsFavouriteStation(item)); [weak rebuild]; [weak.tableView reloadData]; };
    } else if (kind == VSKindShow) {
        cell.titleLabel.text = item[@"title"];
        cell.detailLabel.text = item[@"author"];
        loadImage(item[@"artwork"], cell.cover, @"mic.fill");
        [cell setButtonSymbol:@"chevron.right" tint:SGGrey() label:@"Open"];
        cell.onButton = nil;
        cell.button.userInteractionEnabled = NO;
    } else {
        cell.titleLabel.text = item[@"title"];
        NSMutableArray *bits = [NSMutableArray array];
        NSDate *date = item[@"date"];
        if ([date isKindOfClass:NSDate.class]) {
            [bits addObject:[NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle]];
        }
        NSTimeInterval length = [item[@"duration"] doubleValue], left = VSEpisodePosition(item);
        if (left > 0 && length > left) [bits addObject:[NSString stringWithFormat:@"%@ left", minutes(length - left)]];
        else if (length > 0) [bits addObject:minutes(length)];
        cell.detailLabel.text = [bits componentsJoinedByString:@" · "];
        loadImage([item[@"artwork"] length] ? item[@"artwork"] : self.showArtwork, cell.cover, @"mic.fill");
        [cell setButtonSymbol:nil tint:nil label:nil];
        cell.onButton = nil;
    }
    if (kind != VSKindShow) cell.button.userInteractionEnabled = YES;
    [self markPlaying:cell at:path];
    return cell;
}

- (NSString *)showArtwork { return nil; }

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (self.hasNow && path.section == 0) return;
    VSKind kind;
    NSDictionary *item = [self itemAt:path kind:&kind];
    [self open:item kind:kind];
}

- (void)open:(NSDictionary *)item kind:(VSKind)kind {
    if (kind == VSKindStation) {
        [VSStreamPlayer.shared playStation:item];
        [self showProblemSoon];
    }
}

// A station that won't play says so: the player reports it once its stream fails.
- (void)showProblemSoon {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSString *problem = VSStreamPlayer.shared.problem;
        if (!problem || !self.view.window || self.presentedViewController) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn't play" message:problem
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}
@end

#pragma mark - Radio

@interface VSRadioController : VSListPage
@end

@implementation VSRadioController {
    NSArray<VSStation *> *_popular, *_results;
    NSString *_query, *_problem;
    BOOL _loading;
}

- (void)viewDidLoad {
    self.title = @"Radio";
    [super viewDidLoad];
    _loading = YES;
    [self rebuild];
    VSRadioPopular(^(NSArray<VSStation *> *stations, NSString *error) {
        self->_loading = NO;
        self->_popular = stations;
        self->_problem = error;
        [self rebuild];
        [self.tableView reloadData];
    });
}

- (void)searchFor:(NSString *)query {
    _query = query.length ? query : nil;
    _results = nil;
    if (!_query) { [self rebuild]; [self.tableView reloadData]; return; }
    _loading = YES;
    [self rebuild];
    [self.tableView reloadData];
    NSString *asked = _query;
    VSRadioSearch(query, ^(NSArray<VSStation *> *stations, NSString *error) {
        if (![asked isEqualToString:self->_query]) return;
        self->_loading = NO;
        self->_results = stations;
        self->_problem = error;
        [self rebuild];
        [self.tableView reloadData];
    });
}

- (void)rebuild {
    NSMutableArray *sections = [NSMutableArray array];
    if (_query) {
        if (_results.count) [sections addObject:@{@"title": @"Stations", @"items": _results, @"kind": @(VSKindStation)}];
        self.note = _loading ? @"Searching…" : _problem ?: (_results && !_results.count ? [NSString stringWithFormat:@"No stations called \"%@\".", _query] : nil);
    } else {
        NSArray *favourites = VSFavouriteStations();
        if (favourites.count) [sections addObject:@{@"title": @"Favourites", @"items": favourites, @"kind": @(VSKindStation)}];
        if (_popular.count) [sections addObject:@{@"title": @"Popular", @"items": _popular, @"kind": @(VSKindStation)}];
        self.note = _loading && !favourites.count ? @"Loading stations…" : (!_popular.count && !favourites.count ? (_problem ?: @"No stations.") : nil);
    }
    self.sections = sections;
}
@end

#pragma mark - a show

@interface VSShowController : VSListPage
- (instancetype)initWithShow:(VSShow *)show;
@end

@implementation VSShowController {
    VSShow *_show;
    NSArray<VSEpisode *> *_episodes;
    NSString *_problem;
    BOOL _loading;
    UIButton *_follow;
}

- (instancetype)initWithShow:(VSShow *)show {
    if (!(self = [super initWithPlaceholder:nil])) return nil;
    _show = show;
    return self;
}

- (NSString *)showArtwork { return _show[@"artwork"]; }

- (void)viewDidLoad {
    self.title = _show[@"title"];
    [super viewDidLoad];
    // The show's cover, name and maker, and Follow.
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 132)];
    UIImageView *cover = [UIImageView new];
    cover.clipsToBounds = YES;
    cover.layer.cornerRadius = 10;
    cover.backgroundColor = VSTile();
    cover.tintColor = VSSky();
    loadImage(_show[@"artwork"], cover, @"mic.fill");
    UILabel *title = [UILabel new];
    title.text = _show[@"title"];
    title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    title.textColor = UIColor.whiteColor;
    title.numberOfLines = 2;
    UILabel *author = [UILabel new];
    author.text = _show[@"author"];
    author.font = [UIFont systemFontOfSize:14];
    author.textColor = SGGrey();
    _follow = [UIButton buttonWithType:UIButtonTypeSystem];
    _follow.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    _follow.layer.cornerRadius = 15;
    [_follow addTarget:self action:@selector(toggleFollow) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *v in @[cover, title, author, _follow]) { v.translatesAutoresizingMaskIntoConstraints = NO; [header addSubview:v]; }
    [NSLayoutConstraint activateConstraints:@[
        [cover.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20],
        [cover.topAnchor constraintEqualToAnchor:header.topAnchor constant:12],
        [cover.widthAnchor constraintEqualToConstant:104],
        [cover.heightAnchor constraintEqualToConstant:104],
        [title.leadingAnchor constraintEqualToAnchor:cover.trailingAnchor constant:14],
        [title.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-20],
        [title.topAnchor constraintEqualToAnchor:cover.topAnchor],
        [author.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [author.trailingAnchor constraintEqualToAnchor:title.trailingAnchor],
        [author.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:2],
        [_follow.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [_follow.bottomAnchor constraintEqualToAnchor:cover.bottomAnchor],
        [_follow.heightAnchor constraintEqualToConstant:30],
        [_follow.widthAnchor constraintEqualToConstant:104],
    ]];
    self.tableView.tableHeaderView = header;
    [self styleFollow];
    _loading = YES;
    [self rebuild];
    VSPodcastEpisodes(_show, ^(NSArray<VSEpisode *> *episodes, NSString *error) {
        self->_loading = NO;
        self->_episodes = episodes;
        self->_problem = error;
        [self rebuild];
        [self.tableView reloadData];
    });
}

- (void)styleFollow {
    BOOL following = VSIsFollowedShow(_show);
    [_follow setTitle:following ? @"Following" : @"Follow" forState:UIControlStateNormal];
    // Selected is white with dark text; otherwise an outline.
    [_follow setTitleColor:following ? UIColor.blackColor : UIColor.whiteColor forState:UIControlStateNormal];
    _follow.backgroundColor = following ? UIColor.whiteColor : UIColor.clearColor;
    _follow.layer.borderWidth = following ? 0 : 1;
    _follow.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
}

- (void)toggleFollow {
    VSSetFollowedShow(_show, !VSIsFollowedShow(_show));
    [self styleFollow];
}

- (void)storeChanged { [self styleFollow]; [super storeChanged]; }

- (void)rebuild {
    self.sections = _episodes.count ? @[@{@"title": @"Episodes", @"items": _episodes, @"kind": @(VSKindEpisode)}] : @[];
    self.note = _loading ? @"Loading episodes…" : (_episodes.count ? nil : _problem);
}

- (void)open:(NSDictionary *)item kind:(VSKind)kind {
    if (kind != VSKindEpisode) return;
    VSStreamPlayer *p = VSStreamPlayer.shared;
    if ([p.episode[@"id"] isEqual:item[@"id"]]) { [p toggle]; return; }
    [p playEpisode:item show:_show];
    [self showProblemSoon];
}
@end

#pragma mark - Podcasts

@interface VSPodcastsController : VSListPage
@end

@implementation VSPodcastsController {
    NSArray<VSShow *> *_results;
    NSString *_query, *_problem;
    BOOL _loading;
}

- (void)viewDidLoad {
    self.title = @"Podcasts";
    [super viewDidLoad];
}

- (void)searchFor:(NSString *)query {
    _query = query.length ? query : nil;
    _results = nil;
    if (!_query) { [self rebuild]; [self.tableView reloadData]; return; }
    _loading = YES;
    [self rebuild];
    [self.tableView reloadData];
    NSString *asked = _query;
    VSPodcastSearch(query, ^(NSArray<VSShow *> *shows, NSString *error) {
        if (![asked isEqualToString:self->_query]) return;
        self->_loading = NO;
        self->_results = shows;
        self->_problem = error;
        [self rebuild];
        [self.tableView reloadData];
    });
}

- (void)rebuild {
    NSMutableArray *sections = [NSMutableArray array];
    if (_query) {
        if (_results.count) [sections addObject:@{@"title": @"Shows", @"items": _results, @"kind": @(VSKindShow)}];
        self.note = _loading ? @"Searching…" : _problem ?: (_results && !_results.count ? [NSString stringWithFormat:@"No shows called \"%@\".", _query] : nil);
    } else {
        NSArray *follows = VSFollowedShows();
        if (follows.count) [sections addObject:@{@"title": @"Following", @"items": follows, @"kind": @(VSKindShow)}];
        self.note = follows.count ? nil : @"Search for any show. Follow it and it stays here.";
    }
    self.sections = sections;
}

- (void)open:(NSDictionary *)item kind:(VSKind)kind {
    if (kind != VSKindShow) return;
    SGShowPage(self, [[VSShowController alloc] initWithShow:item]);
}
@end

UIViewController *VSRadioPage(void) { return [[VSRadioController alloc] initWithPlaceholder:@"Search stations"]; }
UIViewController *VSPodcastsPage(void) { return [[VSPodcastsController alloc] initWithPlaceholder:@"Search shows"]; }

BOOL VSIsListenLink(NSString *link) {
    return [link isKindOfClass:NSString.class] && [link.lowercaseString hasPrefix:@"vesper:"];
}

UIViewController *VSListenPageForLink(NSString *link) {
    if (![link isKindOfClass:NSString.class]) return nil;
    NSString *lower = link.lowercaseString;
    if ([lower isEqualToString:@"vesper:radio"]) return VSRadioPage();
    if ([lower isEqualToString:@"vesper:podcasts"]) return VSPodcastsPage();
    return nil;
}
