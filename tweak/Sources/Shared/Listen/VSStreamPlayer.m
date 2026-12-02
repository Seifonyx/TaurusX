#import "VSStreamPlayer.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Lossless/SLLocalPlayer.h"

NSNotificationName const VSStreamPlayerDidChangeNotification = @"vesper.listen.playerDidChange";

static void *kStatusContext = &kStatusContext;
static void *kControlContext = &kControlContext;

@interface VSStreamPlayer () <AVPlayerItemMetadataOutputPushDelegate, SGPlayerStateObserver>
@end

@implementation VSStreamPlayer {
    AVPlayer *_player;
    AVPlayerItem *_item;
    id _timeObserver;
    NSMutableArray<NSArray *> *_targets;   // {command, token}
    CFAbsoluteTime _startedAt;
    NSString *_onAir;                      // the station's current song
    NSString *_artworkFor;                 // the URL the artwork was loaded for
    NSTimeInterval _resumeAt;
    NSTimeInterval _savedAt;
    BOOL _wantsPlay;
}

+ (instancetype)shared {
    static VSStreamPlayer *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [VSStreamPlayer new];
        SGAddPlayerStateObserver(shared);
        // The Downloads page's player starting is not this one's to talk over.
        [NSNotificationCenter.defaultCenter addObserverForName:SLLocalPlayerDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (SLLocalPlayer.shared.playing && shared.active) [shared stop];
            }];
    });
    return shared;
}

#pragma mark state

- (BOOL)active { return _player != nil; }
- (BOOL)playing { return _player != nil && _wantsPlay; }
- (BOOL)loading { return _wantsPlay && _player.timeControlStatus != AVPlayerTimeControlStatusPlaying; }
- (BOOL)live { return _station != nil; }

- (NSString *)title {
    if (_station) return _station[@"name"];
    return _episode[@"title"];
}

- (NSString *)subtitle {
    if (_station) {
        if (_onAir) return _onAir;
        NSString *country = _station[@"country"];
        return [country length] ? [NSString stringWithFormat:@"Live · %@", country] : @"Live";
    }
    return _show[@"title"];
}

- (NSTimeInterval)position {
    if (!_item) return 0;
    double seconds = CMTimeGetSeconds(_item.currentTime);
    return isfinite(seconds) ? MAX(0, seconds) : 0;
}

- (NSTimeInterval)duration {
    if (!_item || _station) return 0;
    double seconds = CMTimeGetSeconds(_item.duration);
    if (isfinite(seconds) && seconds > 0) return seconds;
    return [_episode[@"duration"] doubleValue];
}

- (void)changed {
    [self publishNowPlaying];
    [NSNotificationCenter.defaultCenter postNotificationName:VSStreamPlayerDidChangeNotification object:nil];
}

#pragma mark starting

- (void)playStation:(VSStation *)station {
    NSURL *url = [NSURL URLWithString:station[@"url"] ?: @""];
    if (!url) { _problem = @"This station's address doesn't work."; [self changed]; return; }
    [self tearDown];
    _station = station;
    _episode = nil;
    _show = nil;
    [self startURL:url at:0];
    VSRadioCountClick(station);
    SGLog(@"listen: station %@ (%@ %@)", station[@"name"], station[@"codec"], url.host);
}

- (void)playEpisode:(VSEpisode *)episode show:(VSShow *)show {
    NSURL *url = [NSURL URLWithString:episode[@"url"] ?: @""];
    if (!url) { _problem = @"This episode's address doesn't work."; [self changed]; return; }
    [self tearDown];
    _station = nil;
    _episode = episode;
    _show = show;
    NSTimeInterval left = VSEpisodePosition(episode), length = [episode[@"duration"] doubleValue];
    // Near the end counts as finished: it starts again from the top.
    if (length > 0 && left > length - 30) left = 0;
    [self startURL:url at:left];
    SGLog(@"listen: episode \"%@\" of %@ from %.0f s", episode[@"title"], show[@"title"], left);
}

- (void)startURL:(NSURL *)url at:(NSTimeInterval)seconds {
    _problem = nil;
    _onAir = nil;
    _resumeAt = seconds;
    [SLLocalPlayer.shared stop];
    // Spotify's own sound stops first: two players in one app would play over each other.
    id<SPTPlayer> spotify = SGKaraokePlayer();
    SPTPlayerState *state = spotify.state;
    if (state.isPlaying && !state.isPaused) [spotify pause:nil];
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    [audio setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:nil];
    [audio setActive:YES error:nil];

    _item = [AVPlayerItem playerItemWithURL:url];
    _item.preferredForwardBufferDuration = _station ? 8 : 0;
    AVPlayerItemMetadataOutput *metadata = [[AVPlayerItemMetadataOutput alloc] initWithIdentifiers:nil];
    [metadata setDelegate:self queue:dispatch_get_main_queue()];
    [_item addOutput:metadata];
    [_item addObserver:self forKeyPath:@"status" options:0 context:kStatusContext];
    _player = [AVPlayer playerWithPlayerItem:_item];
    _player.automaticallyWaitsToMinimizeStalling = YES;
    [_player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:kControlContext];
    __weak VSStreamPlayer *weak = self;
    _timeObserver = [_player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(1, 600) queue:dispatch_get_main_queue()
                                                     usingBlock:^(CMTime time) { [weak tick]; }];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ended:)
                                               name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    _wantsPlay = YES;
    _startedAt = CFAbsoluteTimeGetCurrent();
    [_player play];
    [self installCommands];
    [self loadArtwork];
    [self changed];
}

- (void)tearDown {
    if (_episode && _item) VSSetEpisodePosition(_episode, self.position);
    if (_timeObserver) [_player removeTimeObserver:_timeObserver];
    _timeObserver = nil;
    if (_item) {
        [_item removeObserver:self forKeyPath:@"status" context:kStatusContext];
        [NSNotificationCenter.defaultCenter removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    }
    if (_player) [_player removeObserver:self forKeyPath:@"timeControlStatus" context:kControlContext];
    [_player pause];
    _player = nil;
    _item = nil;
    _wantsPlay = NO;
}

- (void)stop {
    if (!_player) return;
    [self tearDown];
    _station = nil;
    _episode = nil;
    _show = nil;
    _artwork = nil;
    _artworkFor = nil;
    _onAir = nil;
    for (NSArray *pair in _targets) [(MPRemoteCommand *)pair[0] removeTarget:pair[1]];
    _targets = nil;
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:VSStreamPlayerDidChangeNotification object:nil];
}

#pragma mark controls

- (void)pause {
    if (!_player) return;
    _wantsPlay = NO;
    [_player pause];
    if (_episode) VSSetEpisodePosition(_episode, self.position);
    [self changed];
}

- (void)resume {
    if (!_player) return;
    // A station paused for a while is behind live and most streams can't seek: it starts again from now.
    if (_station) { VSStation *station = _station; [self playStation:station]; return; }
    id<SPTPlayer> spotify = SGKaraokePlayer();
    SPTPlayerState *state = spotify.state;
    if (state.isPlaying && !state.isPaused) [spotify pause:nil];
    [AVAudioSession.sharedInstance setActive:YES error:nil];
    _wantsPlay = YES;
    _startedAt = CFAbsoluteTimeGetCurrent();
    [_player play];
    [self changed];
}

- (void)toggle { if (self.playing) [self pause]; else [self resume]; }

- (void)seek:(NSTimeInterval)seconds {
    if (!_item || _station) return;
    NSTimeInterval length = self.duration;
    NSTimeInterval to = MAX(0, length > 0 ? MIN(seconds, length - 1) : seconds);
    __weak VSStreamPlayer *weak = self;
    [_item seekToTime:CMTimeMakeWithSeconds(to, 600) completionHandler:^(BOOL finished) { [weak changed]; }];
}

- (void)skipBy:(NSTimeInterval)seconds { [self seek:self.position + seconds]; }

#pragma mark events

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == kStatusContext) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self statusChanged:object]; });
    } else if (context == kControlContext) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self changed]; });
    } else {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    }
}

- (void)statusChanged:(AVPlayerItem *)item {
    if (item != _item) return;
    if (item.status == AVPlayerItemStatusReadyToPlay && _resumeAt > 0) {
        [item seekToTime:CMTimeMakeWithSeconds(_resumeAt, 600) completionHandler:nil];
        _resumeAt = 0;
    }
    if (item.status == AVPlayerItemStatusFailed) {
        SGLog(@"listen: failed to play: %@", item.error.localizedDescription);
        NSString *problem = _station ? @"This station isn't broadcasting right now. Try another one."
                                     : @"This episode couldn't be played.";
        [self stop];
        _problem = problem;
    }
    [self changed];
}

- (void)tick {
    if (!_player) return;
    // An episode's place is kept every 10 seconds, so a quit or a crash loses little.
    if (_episode && _wantsPlay && CFAbsoluteTimeGetCurrent() - _savedAt > 10) {
        _savedAt = CFAbsoluteTimeGetCurrent();
        VSSetEpisodePosition(_episode, self.position);
    }
    [NSNotificationCenter.defaultCenter postNotificationName:VSStreamPlayerDidChangeNotification object:nil];
}

- (void)ended:(NSNotification *)note {
    if (note.object != _item) return;
    if (_episode) VSSetEpisodePosition(_episode, 0);
    _episode = nil;   // finished: its place is not kept
    [self stop];
}

- (void)metadataOutput:(AVPlayerItemMetadataOutput *)output didOutputTimedMetadataGroups:(NSArray<AVTimedMetadataGroup *> *)groups
   fromPlayerItemTrack:(AVPlayerItemTrack *)track {
    if (!_station) return;
    for (AVTimedMetadataGroup *group in groups) {
        for (AVMetadataItem *item in group.items) {
            BOOL title = [item.identifier isEqualToString:@"icy/StreamTitle"] || [item.commonKey isEqualToString:AVMetadataCommonKeyTitle];
            if (!title) continue;
            NSString *clean = VSCleanStreamTitle(item.stringValue);
            if (clean && [clean caseInsensitiveCompare:_station[@"name"] ?: @""] == NSOrderedSame) clean = nil;
            if ((clean || _onAir) && ![clean isEqualToString:_onAir]) {
                _onAir = clean;
                SGLog(@"listen: on air: %@", clean ?: @"(nothing)");
                [self changed];
            }
            return;
        }
    }
}

// Spotify plays again (its own play button, a Connect device): this one gives way.
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!_player || !_wantsPlay) return;
    // Not in the first seconds: Spotify's own pause is still on its way then.
    if (CFAbsoluteTimeGetCurrent() - _startedAt < 3) return;
    if (state.isPlaying && !state.isPaused) {
        SGLog(@"listen: Spotify plays again, stopping");
        [self stop];
    }
}

#pragma mark lock screen

- (void)loadArtwork {
    NSString *link = _station ? _station[@"favicon"] : ([_episode[@"artwork"] length] ? _episode[@"artwork"] : _show[@"artwork"]);
    if (![link isKindOfClass:NSString.class] || !link.length) { _artwork = nil; _artworkFor = nil; return; }
    if ([link isEqualToString:_artworkFor] && _artwork) return;
    _artworkFor = link;
    _artwork = nil;
    NSURL *url = [NSURL URLWithString:link];
    if (!url) return;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self->_artworkFor isEqualToString:link]) return;
            self->_artwork = image;
            [self changed];
        });
    }] resume];
}

- (void)publishNowPlaying {
    if (!_player) return;
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = _station ? (_onAir ?: self.title ?: @"") : (self.title ?: @"");
    NSString *second = _station ? (_onAir ? self.title : @"Live radio") : _show[@"title"];
    if ([second length]) info[MPMediaItemPropertyArtist] = second;
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(self.playing && !self.loading ? 1.0 : 0.0);
    if (_station) {
        info[MPNowPlayingInfoPropertyIsLiveStream] = @YES;
    } else {
        info[MPMediaItemPropertyPlaybackDuration] = @(self.duration);
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(self.position);
        info[MPNowPlayingInfoPropertyMediaType] = @(MPNowPlayingInfoMediaTypeAudio);
    }
    UIImage *art = _artwork;
    if (art) info[MPMediaItemPropertyArtwork] = [[MPMediaItemArtwork alloc] initWithBoundsSize:art.size
                                                                                requestHandler:^UIImage *(CGSize size) { return art; }];
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = info;
}

- (void)installCommands {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    for (NSArray *pair in _targets) [(MPRemoteCommand *)pair[0] removeTarget:pair[1]];
    _targets = [NSMutableArray array];
    __weak VSStreamPlayer *weak = self;
    void (^add)(MPRemoteCommand *, MPRemoteCommandHandlerStatus (^)(MPRemoteCommandEvent *)) =
        ^(MPRemoteCommand *command, MPRemoteCommandHandlerStatus (^handler)(MPRemoteCommandEvent *)) {
            command.enabled = YES;
            [self->_targets addObject:@[command, [command addTargetWithHandler:handler]]];
        };
    typedef MPRemoteCommandHandlerStatus Status;
    add(center.playCommand, ^Status(MPRemoteCommandEvent *event) { [weak resume]; return MPRemoteCommandHandlerStatusSuccess; });
    add(center.pauseCommand, ^Status(MPRemoteCommandEvent *event) { [weak pause]; return MPRemoteCommandHandlerStatusSuccess; });
    add(center.togglePlayPauseCommand, ^Status(MPRemoteCommandEvent *event) { [weak toggle]; return MPRemoteCommandHandlerStatusSuccess; });
    if (_station) return;
    center.skipForwardCommand.preferredIntervals = @[@30];
    center.skipBackwardCommand.preferredIntervals = @[@15];
    add(center.skipForwardCommand, ^Status(MPRemoteCommandEvent *event) { [weak skipBy:30]; return MPRemoteCommandHandlerStatusSuccess; });
    add(center.skipBackwardCommand, ^Status(MPRemoteCommandEvent *event) { [weak skipBy:-15]; return MPRemoteCommandHandlerStatusSuccess; });
    add(center.changePlaybackPositionCommand, ^Status(MPRemoteCommandEvent *event) {
        [weak seek:((MPChangePlaybackPositionCommandEvent *)event).positionTime];
        return MPRemoteCommandHandlerStatusSuccess;
    });
}

@end
