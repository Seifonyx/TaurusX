// Vesper's radio and podcasts (Shared/Listen/VSDirectory.m), the parts below the pages. Checks: Radio Browser's
// answer read into stations an iPhone plays (MP3, AAC, HLS; Ogg, broken, nameless and repeated ones left out), Apple's
// podcast search read into shows, a show's RSS feed read into episodes (CDATA, HTML summaries, itunes:duration,
// newest first, the show's own image and not the <image> block's title), durations, a station's song titles cleaned
// up, favourites, follows and an episode's place kept. Then the real services: popular stations load, one of them
// plays through AVPlayer, a podcast search finds shows and a show's feed has episodes.
// Logs "listen checks: n of m right -- PASS".
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "Shared/Listen/VSListen.h"

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, [what stringByReplacingOccurrencesOfString:@"\n" withString:@" "],
          right ? @"ok" : @"WRONG");
}

static NSData *utf8(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }

static NSString *const kStations = @"["
    "{\"name\":\"Jazz FM\",\"url\":\"http://a.example/jazz.pls\",\"url_resolved\":\"http://a.example/jazz.mp3\",\"codec\":\"MP3\",\"bitrate\":128,\"country\":\"UK\",\"stationuuid\":\"u1\",\"lastcheckok\":1,\"hls\":0},"
    "{\"name\":\"AAC Plus\",\"url_resolved\":\"https://b.example/aac\",\"codec\":\"AAC+\",\"bitrate\":64,\"stationuuid\":\"u2\",\"lastcheckok\":1},"
    "{\"name\":\"Ogg Only\",\"url_resolved\":\"https://c.example/ogg\",\"codec\":\"OGG\",\"stationuuid\":\"u3\",\"lastcheckok\":1},"
    "{\"name\":\"HLS News\",\"url_resolved\":\"https://d.example/live/index.m3u8\",\"codec\":\"\",\"stationuuid\":\"u4\",\"lastcheckok\":1},"
    "{\"name\":\"Jazz FM again\",\"url_resolved\":\"http://a.example/jazz.mp3\",\"codec\":\"MP3\",\"stationuuid\":\"u5\",\"lastcheckok\":1},"
    "{\"name\":\"Broken\",\"url_resolved\":\"https://e.example/x.mp3\",\"codec\":\"MP3\",\"stationuuid\":\"u6\",\"lastcheckok\":0},"
    "{\"name\":\"\",\"url_resolved\":\"https://f.example/x.mp3\",\"codec\":\"MP3\",\"stationuuid\":\"u7\",\"lastcheckok\":1}"
    "]";

static NSString *const kShows = @"{\"resultCount\":2,\"results\":["
    "{\"collectionId\":1200361736,\"collectionName\":\"The Daily\",\"artistName\":\"The New York Times\",\"feedUrl\":\"https://feeds.example/daily\","
    "\"artworkUrl100\":\"https://img.example/100.jpg\",\"artworkUrl600\":\"https://img.example/600.jpg\"},"
    "{\"collectionId\":2,\"collectionName\":\"No Feed\",\"artistName\":\"Nobody\"}]}";

static NSString *const kFeed = @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
    "<rss version=\"2.0\" xmlns:itunes=\"http://www.itunes.com/dtds/podcast-1.0.dtd\"><channel>"
    "<title>Night Shift</title><itunes:author>Vesper Radio</itunes:author>"
    "<image><url>https://img.example/rss-image.jpg</url><title>Not the show's name</title></image>"
    "<itunes:image href=\"https://img.example/show.jpg\"/>"
    "<item><title>Older one</title><enclosure url=\"https://cdn.example/old.mp3\" type=\"audio/mpeg\" length=\"1\"/>"
    "<guid>ep-old</guid><pubDate>Mon, 30 Nov 2026 08:00:00 GMT</pubDate><itunes:duration>300</itunes:duration></item>"
    "<item><title>Newest one</title><enclosure url=\"https://cdn.example/new.mp3\" type=\"audio/mpeg\" length=\"1\"/>"
    "<guid isPermaLink=\"false\">ep-new</guid><pubDate>Wed, 02 Dec 2026 06:30:00 +0000</pubDate>"
    "<itunes:duration>1:02:03</itunes:duration><itunes:image href=\"https://img.example/ep.jpg\"/>"
    "<description><![CDATA[<p>Tonight: <b>jazz</b> &amp; more.</p>]]></description></item>"
    "<item><title>No audio</title><guid>ep-none</guid></item>"
    "</channel></rss>";

@implementation HarnessDelegate {
    AVPlayer *_player;
    NSArray<VSStation *> *_tryStations;
    NSUInteger _tryIndex;
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    self.window.rootViewController.view.backgroundColor = UIColor.blackColor;
    [self.window makeKeyAndVisible];
    [self offline];
    [self popular];
    return YES;
}

- (void)offline {
    NSArray<VSStation *> *stations = VSParseStations(utf8(kStations));
    NSArray *names = [stations valueForKey:@"name"];
    check([names isEqualToArray:@[@"Jazz FM", @"AAC Plus", @"HLS News"]], [NSString stringWithFormat:@"stations kept: %@", names]);
    check([stations.firstObject[@"url"] isEqualToString:@"http://a.example/jazz.mp3"] && [stations.firstObject[@"bitrate"] integerValue] == 128
          && [stations.firstObject[@"uuid"] isEqualToString:@"u1"], [NSString stringWithFormat:@"the resolved address and details: %@", stations.firstObject]);
    check(stations.count == 3 && [stations[2][@"hls"] boolValue] && [stations[2][@"codec"] isEqualToString:@"HLS"],
          @"an .m3u8 station counts as HLS");
    check(VSParseStations(utf8(@"{\"not\":\"a list\"}")).count == 0 && VSParseStations([NSData data]).count == 0, @"nonsense reads as no stations");

    NSArray<VSShow *> *shows = VSParseShows(utf8(kShows));
    check(shows.count == 1 && [shows[0][@"title"] isEqualToString:@"The Daily"] && [shows[0][@"artwork"] hasSuffix:@"600.jpg"]
          && [shows[0][@"id"] isEqualToString:@"1200361736"] && [shows[0][@"feed"] isEqualToString:@"https://feeds.example/daily"],
          [NSString stringWithFormat:@"shows with a feed: %@", shows]);

    NSDictionary *show = nil;
    NSArray<VSEpisode *> *episodes = VSParseFeed(utf8(kFeed), &show);
    check(episodes.count == 2 && [episodes[0][@"title"] isEqualToString:@"Newest one"] && [episodes[1][@"title"] isEqualToString:@"Older one"],
          [NSString stringWithFormat:@"episodes with audio, newest first: %@", [episodes valueForKey:@"title"]]);
    VSEpisode *newest = episodes.firstObject;
    check([newest[@"id"] isEqualToString:@"ep-new"] && [newest[@"url"] isEqualToString:@"https://cdn.example/new.mp3"]
          && [newest[@"duration"] doubleValue] == 3723 && [episodes[1][@"duration"] doubleValue] == 300,
          [NSString stringWithFormat:@"id, audio and length: %@", newest]);
    check([newest[@"summary"] isEqualToString:@"Tonight: jazz & more."] && [newest[@"artwork"] isEqualToString:@"https://img.example/ep.jpg"]
          && [newest[@"date"] isKindOfClass:NSDate.class], [NSString stringWithFormat:@"summary as plain text, own cover, date: %@", newest]);
    check([show[@"title"] isEqualToString:@"Night Shift"] && [show[@"author"] isEqualToString:@"Vesper Radio"]
          && [show[@"artwork"] isEqualToString:@"https://img.example/show.jpg"], [NSString stringWithFormat:@"the show from its feed: %@", show]);

    check(VSParseDuration(@"1:02:03") == 3723 && VSParseDuration(@"62:03") == 3723 && VSParseDuration(@"3723") == 3723
          && VSParseDuration(@"3723.5") == 3723.5 && VSParseDuration(@"about an hour") == 0 && VSParseDuration(nil) == 0
          && VSParseDuration(@"1:2:3:4") == 0, @"durations in every form feeds use");

    check([VSCleanStreamTitle(@"  Miles Davis - So What ") isEqualToString:@"Miles Davis - So What"] && !VSCleanStreamTitle(@" - ")
          && [VSCleanStreamTitle(@"- Nina Simone - Feeling Good -") isEqualToString:@"Nina Simone - Feeling Good"]
          && !VSCleanStreamTitle(@"Unknown") && !VSCleanStreamTitle(@"advert: buy now") && !VSCleanStreamTitle(nil),
          @"a station's song titles cleaned up");

    // The stores, on a clean slate.
    for (VSStation *s in VSFavouriteStations()) VSSetFavouriteStation(s, NO);
    for (VSShow *s in VSFollowedShows()) VSSetFollowedShow(s, NO);
    __block NSUInteger notes = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:VSListenStoreDidChangeNotification object:nil queue:nil
                                                           usingBlock:^(NSNotification *n) { notes++; }];
    VSSetFavouriteStation(stations[0], YES);
    VSSetFavouriteStation(stations[1], YES);
    VSSetFavouriteStation(stations[0], YES);   // again: moves to the top, not a second copy
    NSArray *favs = [VSFavouriteStations() valueForKey:@"name"];
    check([favs isEqualToArray:@[@"Jazz FM", @"AAC Plus"]] && VSIsFavouriteStation(stations[1]) && !VSIsFavouriteStation(stations[2]),
          [NSString stringWithFormat:@"favourites, newest first, once each: %@", favs]);
    VSSetFavouriteStation(stations[0], NO);
    check([[VSFavouriteStations() valueForKey:@"name"] isEqualToArray:@[@"AAC Plus"]] && notes == 4, @"a favourite removed, each change announced");
    VSSetFollowedShow(shows[0], YES);
    check(VSIsFollowedShow(shows[0]) && [VSFollowedShows().firstObject[@"title"] isEqualToString:@"The Daily"], @"a followed show kept");
    VSSetEpisodePosition(newest, 754);
    VSSetEpisodePosition(episodes[1], 3);
    check(VSEpisodePosition(newest) == 754 && VSEpisodePosition(episodes[1]) == 0, @"an episode's place kept, a few seconds is no place");
    VSSetEpisodePosition(newest, 0);
    check(VSEpisodePosition(newest) == 0, @"a finished episode forgets its place");
    [NSNotificationCenter.defaultCenter removeObserver:token];
    VSSetFavouriteStation(stations[1], NO);
    VSSetFollowedShow(shows[0], NO);
}

#pragma mark the real services

- (void)popular {
    VSRadioPopular(^(NSArray<VSStation *> *stations, NSString *error) {
        check(stations.count >= 10 && !error, [NSString stringWithFormat:@"Radio Browser's popular stations: %lu (%@)", (unsigned long)stations.count, error ?: @"no error"]);
        NSMutableArray *plain = [NSMutableArray array];
        for (VSStation *s in stations) if (![s[@"hls"] boolValue] && plain.count < 5) [plain addObject:s];
        self->_tryStations = plain;
        self->_tryIndex = 0;
        [self tryNextStation];
    });
}

// Stations come and go: one of the first five MP3/AAC stations has to play.
- (void)tryNextStation {
    if (_tryIndex >= _tryStations.count) {
        check(NO, @"one of the popular stations plays through AVPlayer");
        [self podcasts];
        return;
    }
    VSStation *station = _tryStations[_tryIndex++];
    [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
    _player = [AVPlayer playerWithURL:[NSURL URLWithString:station[@"url"]]];
    _player.volume = 0;
    [_player play];
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:10];
    [self waitForStation:station until:until];
}

- (void)waitForStation:(VSStation *)station until:(NSDate *)until {
    if (_player.timeControlStatus == AVPlayerTimeControlStatusPlaying && CMTimeGetSeconds(_player.currentTime) > 0.5) {
        check(YES, [NSString stringWithFormat:@"a popular station plays through AVPlayer: %@ (%@)", station[@"name"], station[@"codec"]]);
        [_player pause];
        _player = nil;
        [self podcasts];
        return;
    }
    if (_player.currentItem.status == AVPlayerItemStatusFailed || until.timeIntervalSinceNow < 0) {
        NSLog(@"[harness] %@ did not play (%@), trying the next", station[@"name"], _player.currentItem.error.localizedDescription ?: @"timed out");
        [_player pause];
        [self tryNextStation];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self waitForStation:station until:until];
    });
}

- (void)podcasts {
    VSPodcastSearch(@"the daily", ^(NSArray<VSShow *> *shows, NSString *error) {
        check(shows.count >= 1 && !error, [NSString stringWithFormat:@"Apple's podcast search: %lu shows (%@)", (unsigned long)shows.count, error ?: @"no error"]);
        if (!shows.count) { [self finish]; return; }
        VSPodcastEpisodes(shows[0], ^(NSArray<VSEpisode *> *episodes, NSString *problem) {
            VSEpisode *first = episodes.firstObject;
            check(episodes.count >= 1 && [first[@"url"] hasPrefix:@"http"] && [first[@"title"] length],
                  [NSString stringWithFormat:@"%@'s feed: %lu episodes, newest \"%@\" (%@)", shows[0][@"title"], (unsigned long)episodes.count,
                   first[@"title"], problem ?: @"no error"]);
            [self finish];
        });
    });
}

- (void)finish {
    NSLog(@"[harness] listen checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
