// Mod Settings > Import a playlist: a link pasted, the songs read and looked up, then made into a playlist.
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "PlaylistImport.h"

typedef NS_ENUM(NSInteger, SGImportPhase) {
    SGImportPhaseEmpty,
    SGImportPhaseReading,
    SGImportPhaseMatching,
    SGImportPhaseReady,
    SGImportPhaseCreating,
    SGImportPhaseDone,
    SGImportPhaseFailed,
};

@interface SGPlaylistImportController : SGPage
@property (nonatomic) SGImportPhase phase;
@property (nonatomic, strong) SGImportLink *link;
@property (nonatomic, copy) NSString *name, *problem, *playlistURI;
@property (nonatomic, copy) NSArray<SGImportTrack *> *tracks;
@property (nonatomic) NSUInteger looked;
@end

@implementation SGPlaylistImportController

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = @"Import a Playlist";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIView *note = SGNote(@"Paste a playlist or album link from Apple Music, YouTube Music or Deezer. Each song is looked up on Spotify, "
                          @"and the ones found become a new private playlist in your library.");
    self.tableView.tableHeaderView = note;
    SGFitNote(self.tableView, note, 12, 8);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (NSUInteger)foundCount {
    NSUInteger found = 0;
    for (SGImportTrack *track in self.tracks) if (track.uri) found++;
    return found;
}

- (NSString *)statusText {
    switch (self.phase) {
        case SGImportPhaseEmpty: return nil;
        case SGImportPhaseReading: return [NSString stringWithFormat:@"Reading the %@ page…", SGImportSourceName(self.link.source)];
        case SGImportPhaseMatching:
            return [NSString stringWithFormat:@"Looking up %lu of %lu on Spotify…", (unsigned long)MIN(self.looked + 1, self.tracks.count),
                    (unsigned long)self.tracks.count];
        case SGImportPhaseReady:
        case SGImportPhaseCreating:
            return [NSString stringWithFormat:@"%lu of %lu songs found on Spotify", (unsigned long)self.foundCount, (unsigned long)self.tracks.count];
        case SGImportPhaseDone: return [NSString stringWithFormat:@"Made \"%@\" with %lu songs", self.name, (unsigned long)self.foundCount];
        case SGImportPhaseFailed: return self.problem ?: @"That did not work";
    }
    return nil;
}

- (NSString *)actionText {
    switch (self.phase) {
        case SGImportPhaseReady: return self.foundCount ? [NSString stringWithFormat:@"Make the playlist (%lu songs)", (unsigned long)self.foundCount] : nil;
        case SGImportPhaseCreating: return @"Making the playlist…";
        case SGImportPhaseDone: return @"Open the playlist";
        default: return nil;
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == 1) return self.phase >= SGImportPhaseReady && self.phase != SGImportPhaseFailed ? self.tracks.count : 0;
    return 1 + (self.statusText ? 1 : 0) + (self.actionText ? 1 : 0);
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section == 1 && [self tableView:table numberOfRowsInSection:1] ? (self.name ?: @"Songs") : nil;
}

- (UITableViewCell *)cell:(UITableView *)table {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"import"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"import"];
    cell.backgroundColor = SGCardBackground();
    cell.textLabel.textColor = UIColor.whiteColor;
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.font = [UIFont systemFontOfSize:17];
    cell.detailTextLabel.textColor = SGGrey();
    cell.detailTextLabel.numberOfLines = 2;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.imageView.image = nil;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [self cell:table];
    if (path.section == 1) {
        SGImportTrack *track = self.tracks[path.row];
        cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@", track.title, track.artist];
        if (track.uri) {
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@ · %@", track.sure ? @"" : @"Closest: ", track.matchTitle, track.matchArtist];
            cell.imageView.image = [UIImage systemImageNamed:track.sure ? @"checkmark.circle.fill" : @"checkmark.circle"];
            cell.imageView.tintColor = SGAccentMark();
        } else {
            cell.detailTextLabel.text = track.looked ? @"Not found on Spotify" : @"Not looked up";
            cell.imageView.image = [UIImage systemImageNamed:@"xmark.circle"];
            cell.imageView.tintColor = SGGrey();
        }
        return cell;
    }
    NSInteger row = path.row;
    if (row == 0) {
        cell.textLabel.text = self.link ? @"Another link" : @"Paste a link";
        cell.detailTextLabel.text = self.link ? self.link.url.absoluteString : @"Apple Music, YouTube Music or Deezer";
        cell.imageView.image = [UIImage systemImageNamed:@"link"];
        cell.imageView.tintColor = SGIconColor();
        BOOL busy = self.phase == SGImportPhaseReading || self.phase == SGImportPhaseMatching || self.phase == SGImportPhaseCreating;
        cell.selectionStyle = busy ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
        cell.textLabel.textColor = busy ? SGGrey() : UIColor.whiteColor;
        return cell;
    }
    if (row == 1 && self.statusText) {
        cell.textLabel.text = self.statusText;
        cell.detailTextLabel.text = self.phase == SGImportPhaseReady && self.foundCount < self.tracks.count
            ? @"Songs not found are left out; \"Closest\" ones are worth a look." : nil;
        cell.textLabel.textColor = self.phase == SGImportPhaseFailed ? SGRed() : UIColor.whiteColor;
        return cell;
    }
    cell.textLabel.text = self.actionText;
    cell.textLabel.textColor = SGAccentMark();
    cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    cell.selectionStyle = self.phase == SGImportPhaseCreating ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section != 0) return;
    BOOL busy = self.phase == SGImportPhaseReading || self.phase == SGImportPhaseMatching || self.phase == SGImportPhaseCreating;
    if (busy) return;
    if (path.row == 0) {
        [self askForLink];
        return;
    }
    BOOL actionRow = path.row == (self.statusText ? 2 : 1);
    if (!actionRow) return;
    if (self.phase == SGImportPhaseReady) [self makePlaylist];
    else if (self.phase == SGImportPhaseDone && self.playlistURI) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:self.playlistURI] options:@{} completionHandler:nil];
    }
}

- (void)askForLink {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Playlist or album link"
                                                                   message:@"From Apple Music, YouTube Music or Deezer: Share › Copy Link, then paste it here."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"https://…";
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Import" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf importText:weakAlert.textFields.firstObject.text];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)refresh {
    [self.tableView reloadData];
}

- (void)fail:(NSString *)problem {
    self.problem = problem;
    self.phase = SGImportPhaseFailed;
    [self refresh];
}

- (void)importText:(NSString *)text {
    SGImportLink *link = SGImportLinkFrom(text);
    if (!link) {
        self.link = nil;
        [self fail:@"That is not a playlist or album link from Apple Music, YouTube Music or Deezer."];
        return;
    }
    self.link = link;
    self.tracks = @[];
    self.name = nil;
    self.playlistURI = nil;
    self.looked = 0;
    self.phase = SGImportPhaseReading;
    [self refresh];
    __weak typeof(self) weakSelf = self;
    SGImportRead(link, ^(NSString *name, NSArray<SGImportTrack *> *tracks, NSString *error) {
        typeof(self) page = weakSelf;
        if (!page || page.link != link) return;
        if (!tracks.count) {
            [page fail:error ?: @"No songs could be read from that link."];
            return;
        }
        page.name = name.length ? name : [NSString stringWithFormat:@"From %@", SGImportSourceName(link.source)];
        page.tracks = tracks;
        page.phase = SGImportPhaseMatching;
        [page refresh];
        SGImportMatch(tracks, ^(NSUInteger looked) {
            typeof(self) current = weakSelf;
            if (current.link != link) return;
            current.looked = looked;
            [current.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
        }, ^(NSString *matchError) {
            typeof(self) current = weakSelf;
            if (current.link != link) return;
            if (matchError && !current.foundCount) {
                [current fail:matchError];
                return;
            }
            current.phase = SGImportPhaseReady;
            [current refresh];
        });
    });
}

- (void)makePlaylist {
    NSMutableArray<NSString *> *uris = [NSMutableArray array];
    for (SGImportTrack *track in self.tracks) if (track.uri) [uris addObject:track.uri];
    if (!uris.count) return;
    self.phase = SGImportPhaseCreating;
    [self refresh];
    NSString *description = [NSString stringWithFormat:@"Brought over from %@: %lu of %lu songs found.", SGImportSourceName(self.link.source),
                             (unsigned long)uris.count, (unsigned long)self.tracks.count];
    SGImportLink *link = self.link;
    __weak typeof(self) weakSelf = self;
    SGImportCreatePlaylist(self.name, description, uris, ^(NSString *playlistURI, NSString *error) {
        typeof(self) page = weakSelf;
        if (!page || page.link != link) return;
        if (!playlistURI) {
            [page fail:error ?: @"Spotify did not make the playlist."];
            return;
        }
        page.playlistURI = playlistURI;
        page.phase = SGImportPhaseDone;
        if (error) page.problem = error;
        [page refresh];
    });
}

@end

UIViewController *SGPlaylistImportPage(void) {
    return [SGPlaylistImportController new];
}
