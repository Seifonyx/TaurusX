// Listen: internet radio and podcasts inside Vesper, played by a small player of the mod's own while Spotify is
// paused (the way the Downloads page plays a file, Shared/Lossless/SLLocalPlayer).
//
//     VSDirectory.m      where stations and shows come from: Radio Browser (radio-browser.info, open, keyless),
//                        Apple's podcast search (itunes.apple.com), a show's own RSS feed; favourites and follows
//     VSStreamPlayer.m   AVPlayer for a station or an episode: Spotify paused first, the lock screen's card and
//                        buttons, a station's song title from its stream, and giving way when Spotify plays again
//     VSListenPages.m    the Radio, Podcasts and show pages
//
// Plain Foundation below the pages, so harness/listen runs the parsing and the stores on their own.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// A station: name, url (the stream), favicon, country, tags, codec, bitrate (NSNumber), hls (NSNumber BOOL), uuid.
typedef NSDictionary<NSString *, id> VSStation;
// A show: id (NSString), title, author, artwork, feed. An episode: id, title, url (the audio), date (NSDate),
// duration (NSNumber, seconds; 0 when the feed does not say), summary, artwork, show.
typedef NSDictionary<NSString *, id> VSShow;
typedef NSDictionary<NSString *, id> VSEpisode;

// Radio Browser's answer: stations an iPhone can play (MP3, AAC or HLS), each once, broken ones left out.
NSArray<VSStation *> *VSParseStations(NSData *data);
// Apple's podcast search answer.
NSArray<VSShow *> *VSParseShows(NSData *data);
// A show's RSS feed: its episodes, newest first, and in *show its title, author and artwork.
NSArray<VSEpisode *> *VSParseFeed(NSData *data, NSDictionary *_Nullable *_Nullable show);
// "1:02:03", "62:03", "3723" and "3723.5" all read as seconds; 0 for anything else.
NSTimeInterval VSParseDuration(NSString *_Nullable text);

// The network. Completions run on the main thread; an error is a sentence for people, nil when it worked.
typedef void (^VSStationsDone)(NSArray<VSStation *> *stations, NSString *_Nullable error);
void VSRadioPopular(VSStationsDone done);
void VSRadioSearch(NSString *query, VSStationsDone done);
void VSPodcastSearch(NSString *query, void (^done)(NSArray<VSShow *> *shows, NSString *_Nullable error));
void VSPodcastEpisodes(VSShow *show, void (^done)(NSArray<VSEpisode *> *episodes, NSString *_Nullable error));
// Radio Browser counts a play when a station is started from it; asked and forgotten.
void VSRadioCountClick(VSStation *station);

// Kept in the defaults: favourite stations and followed shows, newest first.
NSArray<VSStation *> *VSFavouriteStations(void);
BOOL VSIsFavouriteStation(VSStation *station);
void VSSetFavouriteStation(VSStation *station, BOOL favourite);
NSArray<VSShow *> *VSFollowedShows(void);
BOOL VSIsFollowedShow(VSShow *show);
void VSSetFollowedShow(VSShow *show, BOOL follow);
// Where an episode was left, in seconds (0 when it was finished or never started).
NSTimeInterval VSEpisodePosition(VSEpisode *episode);
void VSSetEpisodePosition(VSEpisode *episode, NSTimeInterval seconds);

// The song title a station sends in its stream ("Artist - Title"), cleaned up; nil when there is none worth showing.
NSString *_Nullable VSCleanStreamTitle(NSString *_Nullable raw);

extern NSNotificationName const VSListenStoreDidChangeNotification;

NS_ASSUME_NONNULL_END
