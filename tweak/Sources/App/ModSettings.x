#import "Shared/PlaylistImport/PlaylistImport.h"
#import "Shared/Audio/SGAudioPipeline.h"
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "Settings/SGGlowSwitch.h"
#import "Settings/SGVesperArt.h"
#import "App/SettingsMerge.h"
#import "Native/Home/Home.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/Player/PlayerSettings.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Artist/Artist.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Library/Library.h"
#import "Redesigned/Lyrics/Sing.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Redesigned/Search/Search.h"
#import "Shared/Sing/SGSingModel.h"
#import "Shared/Flags/Flags.h"
#import "Shared/AudioEffects/AudioEffectsPage.h"
#import "Shared/Ambient/Ambient.h"
#import "Shared/Flashlight/Flashlight.h"
#import "Shared/Themes3D/SGThemes3DPage.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Jam/WebJam.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Downloads/Downloads.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/Listen/VSListenPages.h"
#import "App/About/About.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Pages.h"


// The Misc page's switch that hides the Discord banner row in modSettingsPage below.
#define SGKeyHideDiscordBanner @"spotifyglass.hide.discordBanner"

static SGModRow *pageRow(NSString *title, NSString *symbol, UIViewController *(^page)(void)) {
    return SGWithSymbol(SGPageRow(title, page), symbol);
}

// TaurusX's home: its name, a card with the version and the update state (Check, or Install when GitHub has a
// newer TaurusX), search over every page, four pages a tap away as cards, then the pages grouped by what they
// are for. Search narrows the list below and folds the cards away while there is a query.
@interface SGQuickCard : UIControl
@property (nonatomic, strong) SGModRow *row;
- (void)refresh;
@end

@implementation SGQuickCard {
    UIImageView *_icon;
    UILabel *_title, *_status;
}

- (instancetype)initWithRow:(SGModRow *)row {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _row = row;
    self.backgroundColor = SGCardBackground();
    self.layer.cornerRadius = 16;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.06].CGColor;
    _icon = [[UIImageView alloc] initWithImage:SGTileImage(row.symbol)];
    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    _title.textColor = UIColor.whiteColor;
    _title.text = row.title;
    _status = [UILabel new];
    _status.font = SGSubtitleFont();
    _status.textColor = SGGrey();
    for (UIView *view in @[_icon, _title, _status]) {
        view.userInteractionEnabled = NO;
        [self addSubview:view];
    }
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self refresh];
    return self;
}

- (void)refresh {
    _status.text = self.row.value ? self.row.value() : @"";
    self.accessibilityLabel = _status.text.length ? [NSString stringWithFormat:@"%@, %@", self.row.title, _status.text] : self.row.title;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    _icon.frame = CGRectMake(14, 14, 24, 24);
    _title.frame = CGRectMake(14, self.bounds.size.height - 56, width - 28, 20);
    _status.frame = CGRectMake(14, self.bounds.size.height - 33, width - 28, 18);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.12 animations:^{ self.alpha = highlighted ? 0.6 : 1; }];
}
@end

// The version card: the TaurusX mark, the version and what the update check said, and its one button.
@interface SGVersionCard : UIView
@property (nonatomic, copy) void (^onButton)(void);
- (void)refreshChecking:(BOOL)checking;
@end

@implementation SGVersionCard {
    UIView *_mark;
    UILabel *_name, *_status;
    UIButton *_button;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = SGCardBackground();
    self.layer.cornerRadius = 18;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.06].CGColor;
    _mark = [UIView new];
    _mark.layer.cornerRadius = 13;
    _mark.layer.cornerCurve = kCACornerCurveContinuous;
    // Vesper's mark (Settings/SGVesperArt.h), drawing itself while an update check runs.
    SGVesperMarkView *glyph = [SGVesperMarkView new];
    glyph.tag = 1;
    [_mark addSubview:glyph];
    _name = [UILabel new];
    _name.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    _name.textColor = UIColor.whiteColor;
    _name.text = [@"Vesper " stringByAppendingString:@(SG_VERSION)];
    _status = [UILabel new];
    _status.font = SGSubtitleFont();
    _button = [UIButton buttonWithType:UIButtonTypeSystem];
    _button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    _button.layer.cornerRadius = 16;
    [_button addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *view in @[_mark, _name, _status, _button]) [self addSubview:view];
    [self refreshChecking:NO];
    return self;
}

- (void)tapped {
    if (self.onButton) self.onButton();
}

- (void)refreshChecking:(BOOL)checking {
    UIColor *accent = SGGreen();
    _mark.backgroundColor = accent;
    SGVesperMarkView *glyph = (SGVesperMarkView *)[_mark viewWithTag:1];
    glyph.tintColor = SGOnAccent();
    glyph.drawing = checking;
    NSString *newer = SGUpdateVersion();
    if (newer) {
        _status.text = [NSString stringWithFormat:@"Vesper %@ is available", newer];
        _status.textColor = accent;
        [_button setTitle:@"Install" forState:UIControlStateNormal];
        [_button setTitleColor:SGOnAccent() forState:UIControlStateNormal];
        _button.backgroundColor = accent;
    } else {
        _status.text = checking ? @"Checking for updates…" : @"Up to date";
        _status.textColor = SGGrey();
        [_button setTitle:@"Check" forState:UIControlStateNormal];
        [_button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        _button.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    }
    _button.enabled = !checking;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    _mark.frame = CGRectMake(14, (height - 52) / 2, 52, 52);
    [_mark viewWithTag:1].frame = CGRectInset(_mark.bounds, 8, 13);
    CGFloat buttonWidth = MAX(72, ceil([_button.titleLabel sizeThatFits:CGSizeMake(200, 32)].width) + 28);
    _button.frame = CGRectMake(width - 14 - buttonWidth, (height - 32) / 2, buttonWidth, 32);
    CGFloat textX = 80, textWidth = CGRectGetMinX(_button.frame) - 10 - textX;
    _name.frame = CGRectMake(textX, height / 2 - 22, textWidth, 22);
    _status.frame = CGRectMake(textX, height / 2 + 2, textWidth, 18);
}
@end

@interface SGTaurusSettingsPage : SGModPage <UITextFieldDelegate>
// Shown under Spotify's own settings on one page: it does not scroll by itself (the page around it does), takes
// the page's background, and its TaurusX title is the heading between the two.
@property (nonatomic) BOOL embedded;
- (instancetype)initWithSections:(NSArray<SGModSection *> *)sections quick:(NSArray<SGModRow *> *)quick;
@end

@implementation SGTaurusSettingsPage {
    NSArray<SGModSection *> *_allSections;
    NSArray<SGModSection *> *_indexedChildSections;
    NSArray<SGModRow *> *_quickRows;
    UIView *_masthead;
    UILabel *_mastheadTitle, *_compactTitle;
    SGVesperMarkView *_mastheadMark;
    SGVersionCard *_versionCard;
    NSArray<SGQuickCard *> *_quickCards;
    UISearchTextField *_searchField;
    BOOL _compactTitleVisible, _searching, _checking;
}

- (instancetype)initWithSections:(NSArray<SGModSection *> *)sections quick:(NSArray<SGModRow *> *)quick {
    if (!(self = [super initWithTitle:@"Vesper" intro:nil sections:sections
                               footer:@"Vesper, built on Taurus by samj, natasha and arnaupq.\nContributor: @Pulse-Ice (EeveeImmersive) · Bug fixes: @darkit\nLocal Canvas, 8D audio, Flashlight sync & 3D Themes: Taurus 2 by useriscoolb"])) return nil;
    _allSections = [sections copy];
    _quickRows = [quick copy];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _masthead = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 400)];
    _masthead.backgroundColor = UIColor.clearColor;
    _masthead.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _mastheadTitle = [UILabel new];
    _mastheadTitle.text = @"Vesper";
    // Vesper's wordmark, in its display face (Kit/SGRTokens.h).
    _mastheadTitle.font = [SGRDisplayFont(UIFontTextStyleLargeTitle, UIFontWeightHeavy, nil) fontWithSize:34];
    _mastheadTitle.textColor = UIColor.whiteColor;
    _mastheadTitle.accessibilityTraits = UIAccessibilityTraitHeader;
    // Vesper's mark before its name, in white, as its sign wherever its page shows.
    _mastheadMark = [SGVesperMarkView new];
    _mastheadMark.tintColor = UIColor.whiteColor;
    _mastheadMark.isAccessibilityElement = NO;
    _versionCard = [SGVersionCard new];
    __weak SGTaurusSettingsPage *weakSelf = self;
    _versionCard.onButton = ^{ [weakSelf versionButton]; };
    _searchField = [[UISearchTextField alloc] initWithFrame:CGRectZero];
    _searchField.placeholder = @"Search settings";
    _searchField.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _searchField.returnKeyType = UIReturnKeyDone;
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.font = [UIFont systemFontOfSize:16];
    _searchField.delegate = self;
    [_searchField addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];
    NSMutableArray<SGQuickCard *> *cards = [NSMutableArray array];
    for (SGModRow *row in _quickRows) {
        SGQuickCard *card = [[SGQuickCard alloc] initWithRow:row];
        [card addTarget:self action:@selector(openQuick:) forControlEvents:UIControlEventTouchUpInside];
        [cards addObject:card];
        [_masthead addSubview:card];
    }
    _quickCards = cards;
    for (UIView *view in @[_mastheadMark, _mastheadTitle, _versionCard, _searchField]) [_masthead addSubview:view];
    self.tableView.tableHeaderView = _masthead;

    if (self.embedded) {
        // One page with Spotify's (3 December): the Vesper title and every row in one list, no groups, cards,
        // version card or search. The version card held the only Update button, so the list starts with an Update
        // row in its place (3 December: on 0.60.6.63 there was no way to update to 0.60.6.64).
        NSMutableArray<SGModRow *> *rows = [NSMutableArray arrayWithObject:[self updateRow]];
        for (SGModSection *section in _allSections) [rows addObjectsFromArray:section.rows];
        _allSections = @[SGSection(nil, rows)];
        [self setSections:_allSections];
        for (UIView *view in _quickCards) [view removeFromSuperview];
        _quickCards = @[];
        [_versionCard removeFromSuperview];
        [_searchField removeFromSuperview];
        self.tableView.scrollEnabled = NO;
        self.tableView.backgroundColor = UIColor.clearColor;
        self.tableView.scrollsToTop = NO;
    }
    _compactTitle = [UILabel new];
    _compactTitle.text = @"Vesper";
    _compactTitle.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _compactTitle.textColor = UIColor.whiteColor;
    [_compactTitle sizeToFit];
    _compactTitle.alpha = 0;
    _compactTitle.accessibilityElementsHidden = YES;
    if (!self.embedded) self.navigationItem.titleView = _compactTitle;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateChecked)
                                               name:SGUpdateCheckedNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGUpdateCheckedNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    for (SGQuickCard *card in _quickCards) [card refresh];
    [_versionCard refreshChecking:_checking];
}

- (void)updateChecked {
    _checking = NO;
    [_versionCard refreshChecking:NO];
    // The Update row reads _checking: drawn again once it is cleared, whichever observer ran first.
    if (self.embedded && self.isViewLoaded) [self.tableView reloadData];
}

// The version card's work as a row: "Install 0.60.6.64" when GitHub has a newer build (tapping installs it), else
// this build's number and "up to date" (tapping checks again).
- (SGModRow *)updateRow {
    __weak SGTaurusSettingsPage *weakSelf = self;
    SGModRow *row = SGStatActionRow(@"Update", nil, ^NSString *{
        SGTaurusSettingsPage *page = weakSelf;
        return SGUpdateRowText(page && page->_checking);
    }, ^{
        [weakSelf versionButton];
    });
    row.refreshOn = SGUpdateCheckedNotification;
    row.symbol = @"arrow.down.circle";
    return row;
}

- (void)versionButton {
    if (SGUpdateVersion()) {
        SGUpdateInstall();
        return;
    }
    _checking = YES;
    [_versionCard refreshChecking:YES];
    if (self.embedded && self.isViewLoaded) [self.tableView reloadData];
    SGCheckForUpdate();
}

- (void)openQuick:(SGQuickCard *)card {
    if (card.row.page) SGShowPage(self, card.row.page());
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

static void collectSectionsFromPage(NSString *prefix, SGModPage *page, NSMutableArray<SGModSection *> *into, int depth) {
    if (![page isKindOfClass:SGModPage.class] || depth > 2) return;
    for (SGModSection *sec in page.sections) {
        NSString *secTitle = sec.title.length ? [NSString stringWithFormat:@"%@ › %@", prefix, sec.title] : prefix;
        [into addObject:SGSection(secTitle, sec.rows)];
        for (SGModRow *row in sec.rows) {
            if (row.page && depth < 2) {
                UIViewController *child = row.page();
                if ([child isKindOfClass:SGModPage.class]) {
                    collectSectionsFromPage([NSString stringWithFormat:@"%@ › %@", prefix, row.title], (SGModPage *)child, into, depth + 1);
                }
            }
        }
    }
}

- (NSArray<SGModSection *> *)indexedChildSections {
    if (_indexedChildSections) return _indexedChildSections;
    NSMutableArray<SGModSection *> *collected = [NSMutableArray array];
    for (SGModSection *sec in _allSections) {
        for (SGModRow *row in sec.rows) {
            if (!row.page || [row.title isEqualToString:@"All flags"]) continue;
            UIViewController *child = row.page();
            if ([child isKindOfClass:SGModPage.class]) {
                collectSectionsFromPage(row.title, (SGModPage *)child, collected, 1);
            }
        }
    }
    _indexedChildSections = [collected copy];
    return _indexedChildSections;
}

- (void)searchChanged:(UITextField *)field {
    NSString *query = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL searching = query.length > 0;
    if (searching != _searching) {
        _searching = searching;
        [UIView animateWithDuration:0.2 animations:^{
            for (UIView *view in self->_quickCards) view.alpha = searching ? 0 : 1;
            self->_versionCard.alpha = searching ? 0 : 1;
        }];
        [self.view setNeedsLayout];
    }
    if (!searching) {
        [self setSections:_allSections];
        return;
    }
    NSMutableArray<SGModSection *> *results = [NSMutableArray array];
    NSMutableArray<SGModRow *> *rootMatches = [NSMutableArray array];
    for (SGModSection *sec in _allSections) {
        for (SGModRow *row in sec.rows) {
            if ([row.title localizedCaseInsensitiveContainsString:query]
                || (row.subtitle && [row.subtitle localizedCaseInsensitiveContainsString:query])) {
                [rootMatches addObject:row];
            }
        }
    }
    if (rootMatches.count) [results addObject:SGSection(@"Pages", rootMatches)];
    for (SGModSection *sec in [self indexedChildSections]) {
        NSMutableArray<SGModRow *> *matchingRows = [NSMutableArray array];
        for (SGModRow *row in sec.rows) {
            if ([row.title localizedCaseInsensitiveContainsString:query]
                || (row.subtitle && [row.subtitle localizedCaseInsensitiveContainsString:query])
                || (sec.title && [sec.title localizedCaseInsensitiveContainsString:query])) {
                [matchingRows addObject:row];
            }
        }
        if (matchingRows.count) [results addObject:SGSection(sec.title, matchingRows)];
    }
    [self setSections:results];
}

// Title, version card, search, then the cards two to a row; while searching only the title and the field.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.tableView.bounds.size.width;
    if (width <= 0) return;
    // Inside Spotify's Settings: its 12pt sides and its font for the TaurusX heading between the two lists.
    CGFloat side = self.embedded ? 12 : 16, y = self.embedded ? 28 : 4;
    if (self.embedded) _mastheadTitle.font = [SGSpotifyHeadingFont() fontWithSize:28];
    // The mark before the name, as tall as its capitals and a little over (Settings/SGVesperArt.h).
    SGVesperPlaceMarkBeforeTitle(_mastheadMark, _mastheadTitle, CGRectMake(side + (self.embedded ? 0 : 4), y, width - 2 * side - (self.embedded ? 0 : 4), 41));
    static BOOL logged;
    if (!logged) {
        logged = YES;
        SGLog(@"identity: Vesper's mark before its title, %.0fx%.0f pt at %.0f,%.0f, the title from x %.0f%@",
              _mastheadMark.frame.size.width, _mastheadMark.frame.size.height, _mastheadMark.frame.origin.x,
              _mastheadMark.frame.origin.y, _mastheadTitle.frame.origin.x,
              self.embedded ? @" (in Spotify's Settings)" : @"");
    }
    y += 41 + 14;
    if (self.embedded) {
        y -= 6;
    } else if (!_searching) {
        _versionCard.frame = CGRectMake(side, y, width - 2 * side, 80);
        y += 80 + 16;
    }
    if (!self.embedded) {
        _searchField.frame = CGRectMake(side, y, width - 2 * side, 40);
        y += 40 + 16;
    }
    if (!_searching && _quickCards.count) {
        CGFloat gap = 10, cardWidth = floor((width - 2 * side - gap) / 2), cardHeight = 96;
        for (NSUInteger i = 0; i < _quickCards.count; i++) {
            NSUInteger column = i % 2, line = i / 2;
            _quickCards[i].frame = CGRectMake(side + column * (cardWidth + gap), y + line * (cardHeight + gap), cardWidth, cardHeight);
        }
        NSUInteger lines = (_quickCards.count + 1) / 2;
        y += lines * cardHeight + (lines - 1) * gap + 4;
    }
    if (_masthead.bounds.size.width != width || _masthead.bounds.size.height != y) {
        _masthead.frame = CGRectMake(0, 0, width, y);
        self.tableView.tableHeaderView = _masthead;
    }
    [self updateCompactTitleForScrollView:self.tableView];
    // Embedded, the page around it sizes it to its rows: a change in them (a search) has it measured again. Compared
    // with the height it is given (its rows' rounded up), or a fraction under half a point asked for it again and again.
    UIView *host = self.tableView.superview;
    if (self.embedded && host && fabs(self.tableView.bounds.size.height - ceil(self.tableView.contentSize.height)) > 0.5) {
        [host setNeedsLayout];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self updateCompactTitleForScrollView:scrollView];
}

- (void)updateCompactTitleForScrollView:(UIScrollView *)scrollView {
    if (self.embedded) return;
    CGFloat scrolled = scrollView.contentOffset.y + scrollView.adjustedContentInset.top;
    BOOL show = scrolled >= CGRectGetMaxY(_mastheadTitle.frame);
    if (show == _compactTitleVisible) return;
    _compactTitleVisible = show;
    _compactTitle.accessibilityElementsHidden = !show;
    [UIView animateWithDuration:0.18 animations:^{ self->_compactTitle.alpha = show ? 1 : 0; }];
}

@end

static UIViewController *miscSettingsPage(void) {
    SGModRow *hideSigning = SGHideRow(@"Hide the lock screen alert", @"Hide the notice that this build cannot be opened from the lock screen", SGKeyHideSigningWarning);
    SGModRow *hideDiscord = SGHideRow(@"Hide the Discord row", @"Hide the Discord row at the bottom of the Vesper page", SGKeyHideDiscordBanner);
    SGModSection *banners = SGSection(nil, @[
        SGWithSymbol(hideSigning, @"lock.slash"),
        SGWithSymbol(hideDiscord, @"bubble.left.and.bubble.right"),
    ]);
    return [[SGModPage alloc] initWithTitle:@"More" intro:SGRestartNote sections:@[banners] footer:nil];
}

static UIViewController *modSettingsPage(void) {
    // Opening the page is the only thing that asks; the cache keeps it to once every six hours.
    SGCheckForUpdate();
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    SGModRow *signing = SGSigningWarningRow();
    if (signing) {
        signing.visible = ^BOOL { return !SGFlag(SGKeyHideSigningWarning, NO); };
        [sections addObject:SGSection(nil, @[signing])];
    }
    SGModRow *audioEffects = pageRow(@"Audio Lab", @"slider.horizontal.3", ^UIViewController *{ return SGDSPSettingsPage(); });
    // Where Spotify's sound cannot be reached (LiveContainer, some injectors), what needs it is left out.
    BOOL hears = SGAudioPipelineReachable();
    audioEffects.value = ^NSString *{ return SGDSPSummary(); };
    SGModRow *downloads = pageRow(@"Downloads", @"arrow.down.circle", ^UIViewController *{ return SGDownloadsSettingsPage(); });
    downloads.value = ^NSString *{ return SGDownloadsRowSummary(); };
    downloads.refreshOn = SGDownloadsDidChangeNotification;
    SGModRow *ambient = pageRow(@"Ambient", @"cloud.rain", ^UIViewController *{ return SGAmbientSettingsPage(); });
    ambient.value = ^NSString *{ return SGAmbientSummary(); };
    ambient.refreshOn = SGAmbientDidChangeNotification;
    SGModRow *autoMix = pageRow(@"AutoMix", @"waveform.path", ^UIViewController *{ return SGAutoMixSettingsPage(); });
    autoMix.value = ^NSString *{ return SGFlag(SGKeyAutoMix, NO) ? SGAutoMixStatus() : @"Off"; };
    autoMix.refreshOn = SGAutoMixStatusDidChangeNotification;
    // Web Jam also lives under Premium, ads & privacy → Jam; this row makes the browser queue findable.
    SGModRow *webJam = pageRow(@"Web Jam", @"globe", ^UIViewController *{ return SGWebJamPage(); });
    webJam.value = ^NSString *{ return SGWebJamStatus(); };
    webJam.refreshOn = SGWebJamDidChangeNotification;
    SGModRow *lockScreen = pageRow(@"Lock Screen", @"lock.iphone", ^UIViewController *{ return SGLockScreenSettingsPage(); });
    lockScreen.value = ^NSString *{ return SGLockScreenLyricsViewEnabled() ? @"Lyrics" : @"Artwork"; };

    // Vesper's settings, grouped by what people come to change (3 December): the sound, the player and what plays
    // around it, music beyond Spotify's, the look, then the rest. Names are plain words; Audio effects is Audio Lab.
    NSMutableArray<SGModRow *> *sound = [NSMutableArray array];
    if (hears) [sound addObject:audioEffects];
    [sound addObject:autoMix];
    SGModRow *karaoke = nil;
    // Sing's microphone is the redesigned player's, so Karaoke is the redesign's; its row follows a download.
    if (SGRedesignedUIStored() && hears) {
        karaoke = pageRow(@"Karaoke", @"music.mic", ^UIViewController *{ return SGRKaraokeSettingsPage(); });
        karaoke.value = ^NSString *{ return SGRKaraokeSummary(); };
        karaoke.refreshOn = SGSingModelDidChangeNotification;
        [sound addObject:karaoke];
    }
    [sound addObject:ambient];

    NSMutableArray<SGModRow *> *player = [NSMutableArray arrayWithArray:@[
        pageRow(@"Player", @"play.circle", ^UIViewController *{ return SGPlayerSettingsPage(); }),
        pageRow(@"Lyrics", @"text.quote", ^UIViewController *{ return SGLyricsSettingsPage(); }),
        lockScreen,
    ]];
    if (@available(iOS 17.0, *)) {
        SGModRow *liveActivity = pageRow(@"Live Activity", @"platter.filled.top.iphone", ^UIViewController *{ return SGLiveActivitySettingsPage(); });
        liveActivity.value = ^NSString *{ return SGLiveActivitySummary(); };
        [player addObject:liveActivity];
    }
    // Flashlight sync and 3D Themes come from the Taurus 2 fork (gitlab.com/useriscoolb/taurus-3).
    SGModRow *flashlight = pageRow(@"Flashlight sync", @"flashlight.on.fill", ^UIViewController *{ return SGFlashlightSettingsPage(); });
    flashlight.value = ^NSString *{ return SGFlashlightEnabled() ? SGFlashlightStatus() ?: @"On" : @"Off"; };
    flashlight.refreshOn = SGFlashlightStatusDidChangeNotification;
    [player addObjectsFromArray:@[
        pageRow(@"Vibrations", @"iphone.radiowaves.left.and.right", ^UIViewController *{ return SGVibrationsSettingsPage(); }),
        pageRow(@"AirPods gestures", @"airpods", ^UIViewController *{ return SGHeadGesturesSettingsPage(); }),
        flashlight,
    ]];

    SGModRow *radio = pageRow(@"Radio", @"dot.radiowaves.left.and.right", ^UIViewController *{ return VSRadioPage(); });
    NSArray<SGModRow *> *listen = @[
        radio,
        pageRow(@"Podcasts", @"mic", ^UIViewController *{ return VSPodcastsPage(); }),
        pageRow(@"Your files", @"folder", ^UIViewController *{ return SGLocalFilesSettingsPage(); }),
        downloads,
        webJam,
        pageRow(@"Listening stats", @"chart.bar", ^UIViewController *{ return SGListeningStatsPage(); }),
        pageRow(@"Import a playlist", @"square.and.arrow.down.on.square", ^UIViewController *{ return SGPlaylistImportPage(); }),
    ];

    NSMutableArray<SGModRow *> *look = [NSMutableArray arrayWithArray:@[
        pageRow(@"Appearance", @"paintpalette", ^UIViewController *{ return SGAppearanceSettingsPage(); }),
        pageRow(@"Tab bar", @"dock.rectangle", ^UIViewController *{ return SGNavbarPage(); }),
    ]];
    if (SGRedesignedUIStored()) {
        [look addObject:pageRow(@"Home", @"house", ^UIViewController *{ return SGRHomeSettingsPage(); })];
        [look addObject:pageRow(@"Search", @"magnifyingglass", ^UIViewController *{ return SGRSearchSettingsPage(); })];
        [look addObject:pageRow(@"Library", @"books.vertical", ^UIViewController *{ return SGRLibrarySettingsPage(); })];
        [look addObject:pageRow(@"Playlists", @"music.note.list", ^UIViewController *{ return SGRPlaylistSettingsPage(); })];
        [look addObject:pageRow(@"Albums", @"square.stack", ^UIViewController *{ return SGRAlbumSettingsPage(); })];
        [look addObject:pageRow(@"Artists", @"person.2", ^UIViewController *{ return SGRArtistSettingsPage(); })];
    }
    else [look addObject:pageRow(@"Home & Library", @"house", ^UIViewController *{ return SGHomeSettingsPage(); })];
    [look addObject:pageRow(@"3D Themes", @"snowflake", ^UIViewController *{ return [SGThemes3DMenu makePageViewController]; })];

    NSArray<SGModRow *> *advanced = @[
        pageRow(@"Premium, ads & privacy", @"crown", ^UIViewController *{ return SGAdsSettingsPage(); }),
        pageRow(@"Labs", @"testtube.2", ^UIViewController *{ return SGLabsPage(); }),
        pageRow(@"More", @"ellipsis.circle", ^UIViewController *{ return miscSettingsPage(); }),
        pageRow(@"All flags", @"flag", ^UIViewController *{ return SGAllFlagsPage(); }),
    ];

    SGModRow *mod = pageRow(@"About Vesper", @"info.circle", ^UIViewController *{ return SGAboutPage(); });
    mod.value = ^NSString *{ return @(SG_VERSION); };
    SGModRow *discord = SGLinkRow(@"Taurus Discord", @"Release pings, help and previews", SGDiscordURL);
    discord.image = SGDiscordIcon();
    discord.visible = ^BOOL { return !SGFlag(SGKeyHideDiscordBanner, NO); };

    [sections addObjectsFromArray:@[
        SGSection(@"Sound", sound),
        SGSection(@"Player", player),
        SGSection(@"Listen", listen),
        SGSection(@"Look", look),
        SGSection(@"Advanced", advanced),
        SGSection(@"About", @[mod, discord]),
    ]];
    // The four cards a tap away: Vesper's sound, its radio, the lock screen and AutoMix.
    NSMutableArray<SGModRow *> *quick = [NSMutableArray array];
    if (hears) [quick addObject:audioEffects];
    [quick addObjectsFromArray:@[radio, lockScreen, autoMix]];
    return [[SGTaurusSettingsPage alloc] initWithSections:sections quick:quick];
}

#pragma mark - opening TaurusX's page

// TaurusX's page has no row of its own in the side drawer (asked on 2 December: it is under Settings already); a long
// press on the tab bar and the driver open it straight away.
static UINavigationController *navigationIn(UIViewController *page) {
    if ([page isKindOfClass:UINavigationController.class]) return (UINavigationController *)page;
    for (UIViewController *child in page.childViewControllers) {
        UINavigationController *found = navigationIn(child);
        if (found) return found;
    }
    return nil;
}

// The tab bar's controller holds no stack itself; the selected tab's sits among its parent's children.
void SGOpenModSettings(UIView *source) {
    UIViewController *owner = nil;
    for (UIResponder *r = source; r && !owner; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) owner = (UIViewController *)r;
    }
    UINavigationController *nav = nil;
    for (UIViewController *page = owner; page && !nav; page = page.parentViewController) nav = navigationIn(page);
    SGShowPage(nav.topViewController ?: SGTopController(), modSettingsPage());
}

static char kEmbedKey;

// Vesper's page under Spotify's own settings list, as tall as all its rows, laid out with SettingsMerge: Spotify's
// title over its rows, Vesper's where Spotify's Log out was, and Log out last.
static void placeEmbedded(UICollectionView *list, SGTaurusSettingsPage *page) {
    UITableView *table = page.tableView;
    CGFloat width = list.bounds.size.width;
    if (width <= 0) return;
    // Vesper's rows take Spotify's fonts once its rows are there to read them from.
    if (SGSpotifyLookFrom(list, table)) {
        [table reloadData];
        [page.view setNeedsLayout];
        [table layoutIfNeeded];
    }
    if (table.bounds.size.width != width) {
        table.frame = CGRectMake(0, table.frame.origin.y, width, MAX(table.bounds.size.height, 600));
        [table layoutIfNeeded];
    }
    SGSettingsMergePlace(list, table, ceil(table.contentSize.height), [SGSpotifyHeadingFont() fontWithSize:28]);
}

static void removeEmbedded(UICollectionView *list) {
    SGTaurusSettingsPage *page = objc_getAssociatedObject(list, &kEmbedKey);
    if (!page) return;
    [page willMoveToParentViewController:nil];
    [page.tableView removeFromSuperview];
    [page removeFromParentViewController];
    SGSettingsMergeRemove(list);
    objc_setAssociatedObject(list, &kEmbedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIViewController *settingsListIn(UIViewController *page, Class kind) {
    if ([page isKindOfClass:kind]) return page;
    for (UIViewController *child in page.childViewControllers) {
        UIViewController *found = settingsListIn(child, kind);
        if (found) return found;
    }
    return nil;
}

static BOOL isSettingsRoot(UIViewController *list) {
    for (UIViewController *page in list.navigationController.viewControllers) {
        UIViewController *found = settingsListIn(page, list.class);
        if (found) return found == list;
    }
    return YES;
}

// Spotify's settings and TaurusX's on one page: TaurusX's whole page goes under the root list, its TaurusX title
// the heading between them. Its pages push onto Spotify's own stack, as the list is its parent.
%hook _TtC21Settings_PlatformImpl26SettingsListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *controller = (UIViewController *)self;
    BOOL root = isSettingsRoot(controller);
    for (UIView *sub in controller.view.subviews) {
        if (![sub isKindOfClass:UICollectionView.class]) continue;
        UICollectionView *list = (UICollectionView *)sub;
        if (!root) {
            removeEmbedded(list);
            continue;
        }
        if (objc_getAssociatedObject(list, &kEmbedKey)) continue;
        SGTaurusSettingsPage *page = (SGTaurusSettingsPage *)modSettingsPage();
        page.embedded = YES;
        page.spotifyStyle = YES;
        [controller addChildViewController:page];
        [list addSubview:page.tableView];
        [page didMoveToParentViewController:controller];
        objc_setAssociatedObject(list, &kEmbedKey, page, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        placeEmbedded(list, page);
    }
}
%end

// Spotify's "Settings & privacy" is just Settings: the page's title, the drawer's row and the header.
// Matched loosely: the drawer writes it in other cases and with non-breaking spaces, and some builds say "and".
static BOOL isSettingsAndPrivacy(NSString *text) {
    if (![text isKindOfClass:NSString.class] || text.length < 16 || text.length > 32) return NO;
    NSString *squeezed = [[text.lowercaseString componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                          componentsJoinedByString:@""];
    return [squeezed isEqualToString:@"settings&privacy"] || [squeezed isEqualToString:@"settingsandprivacy"];
}

static NSString *renamedSettings(NSString *text) {
    return isSettingsAndPrivacy(text) ? @"Settings" : text;
}

static NSAttributedString *renamedSettingsAttributed(NSAttributedString *text) {
    if (![text isKindOfClass:NSAttributedString.class] || !isSettingsAndPrivacy(text.string)) return text;
    return [[NSAttributedString alloc] initWithString:@"Settings" attributes:[text attributesAtIndex:0 effectiveRange:NULL]];
}

// Whatever drew the row's text: a label, a text view or a button.
static void renameSettingsIn(UIView *root) {
    SGForEachView(root, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)view;
            if (isSettingsAndPrivacy(label.text)) label.attributedText = renamedSettingsAttributed(label.attributedText);
        } else if ([view isKindOfClass:UITextView.class]) {
            UITextView *textView = (UITextView *)view;
            if (isSettingsAndPrivacy(textView.text)) textView.attributedText = renamedSettingsAttributed(textView.attributedText);
        }
        if (isSettingsAndPrivacy(view.accessibilityLabel)) view.accessibilityLabel = @"Settings";
    });
}

%hook UINavigationItem
- (void)setTitle:(NSString *)title {
    %orig(renamedSettings(title));
}
%end

static UIColor *planBadgeColor(void) {
    if (!SGRedesignedUI()) return SGGreen();
    NSInteger rgb = SGInt(@"spotifyglass.redesign.accent", 0x37F200);
    if (rgb < 0 || rgb > 0xFFFFFF) return SGGreen();
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0 alpha:1];
}

static __weak UIView *sg_drawerRoot;
static char kPlanBadgeLabelKey;

static NSString *sidebarBadgeText(void) {
    NSString *text = [NSUserDefaults.standardUserDefaults stringForKey:SGKeySidebarBadgeText];
    return text.length ? text : @"Vesper";
}

static BOOL isSidebarBadgeText(NSString *text) {
    return [text isEqualToString:@"Spotify Free"] || [text isEqualToString:@"Taurine"]
        || [text isEqualToString:@"Taurus"] || [text isEqualToString:@"Vesper"]
        || [text isEqualToString:sidebarBadgeText()];
}

static BOOL isDrawerBadgeLabel(UILabel *label) {
    for (UIView *view = label; view; view = view.superview) {
        if (view == sg_drawerRoot ||
            [NSStringFromClass(view.class) containsString:@"SideDrawerListCollectionView"]) return YES;
    }
    return NO;
}

static BOOL isPlanBadgeLabel(UILabel *label) {
    return objc_getAssociatedObject(label, &kPlanBadgeLabelKey) != nil || isSidebarBadgeText(label.text);
}

static void stylePlanBadgeLabel(UILabel *label) {
    UIColor *color = planBadgeColor();
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    [color getRed:&red green:&green blue:&blue alpha:&alpha];
    NSString *text = sidebarBadgeText();
    if (![label.text isEqualToString:text]) label.text = text;
    label.textColor = (0.2126 * red + 0.7152 * green + 0.0722 * blue) > 0.55 ? UIColor.blackColor : UIColor.whiteColor;
    label.backgroundColor = color;
    label.layer.backgroundColor = color.CGColor;
    label.layer.cornerRadius = MIN(8, CGRectGetHeight(label.bounds) / 2);
    label.clipsToBounds = YES;
    objc_setAssociatedObject(label, &kPlanBadgeLabelKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    CGRect labelBounds = label.bounds;
    for (UIView *badge = label.superview; badge && badge != sg_drawerRoot; badge = badge.superview) {
        CGRect labelFrame = [label convertRect:labelBounds toView:badge];
        if (badge.bounds.size.width > CGRectGetWidth(labelFrame) + 80 ||
            badge.bounds.size.height > CGRectGetHeight(labelFrame) + 32) break;
        badge.backgroundColor = color;
        badge.layer.backgroundColor = color.CGColor;
        badge.layer.cornerRadius = MIN(8, CGRectGetHeight(badge.bounds) / 2);
        badge.layer.masksToBounds = YES;
    }
}

static void updatePlanBadge(UIView *root) {
    SGForEachView(root, ^(UIView *view) {
        if (![view isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)view;
        if (!isPlanBadgeLabel(label)) return;
        stylePlanBadgeLabel(label);
    });
}

%hook UILabel
- (void)setText:(NSString *)text {
    text = renamedSettings(text);
    %orig(text);
    if (![text isKindOfClass:NSString.class]) return;
    if (![text isEqualToString:@"Spotify Free"] && ![text isEqualToString:@"Taurine"] &&
        ![text isEqualToString:@"Taurus"] && ![text isEqualToString:@"Vesper"]) return;
    if (!isDrawerBadgeLabel(self)) return;
    stylePlanBadgeLabel(self);
}

- (void)setAttributedText:(NSAttributedString *)text {
    %orig(renamedSettingsAttributed(text));
}
%end

%hook UIButton
- (void)setTitle:(NSString *)title forState:(UIControlState)state {
    %orig(renamedSettings(title), state);
}
%end

// Keep the drawer's plan badge current as Spotify rebuilds its view.
%hook _TtC23SideDrawer_ListPageImpl18ListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    sg_drawerRoot = ((UIViewController *)self).view;
    updatePlanBadge(sg_drawerRoot);
    renameSettingsIn(sg_drawerRoot);
}
%end

// The lists lay out after their controllers and again whenever their content changes.
%hook UICollectionView
- (void)layoutSubviews {
    %orig;
    SGTaurusSettingsPage *embedded = objc_getAssociatedObject(self, &kEmbedKey);
    if (embedded) placeEmbedded(self, embedded);
    // Every collection view, on every scrolled frame: the class's answer is kept, so its name is built once.
    static CFMutableDictionaryRef seen;
    if (!seen) seen = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    Class cls = object_getClass(self);
    const void *known = CFDictionaryGetValue(seen, (__bridge const void *)cls);
    if (!known) {
        known = [NSStringFromClass(cls) containsString:@"SideDrawerListCollectionView"] ? kCFBooleanTrue : kCFBooleanFalse;
        CFDictionarySetValue(seen, (__bridge const void *)cls, known);
    }
    BOOL drawerList = known == kCFBooleanTrue;
    if (drawerList) {
        updatePlanBadge(self);
        renameSettingsIn(self);
    }
}
%end

%ctor {
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:SGSidebarBadgeTextDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
        if (sg_drawerRoot) updatePlanBadge(sg_drawerRoot);
    }];
    SGRequireClasses(@[@"_TtC21Settings_PlatformImpl26SettingsListViewController", @"_TtC23SideDrawer_ListPageImpl18ListViewController"]);
    SGRegisterPages();
    SGCheckSigningOnce();
    SGOfferTweakRepairOnce();
    SGOfferCloseLogOnce();
}
