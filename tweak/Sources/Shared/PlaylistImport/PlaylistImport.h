// Bringing a playlist or an album from another service into Spotify: a public link from Deezer, Apple Music or
// YouTube Music is read for its songs (nothing is signed in to there), each song is looked up in Spotify's catalog
// and ranked as Your files' matches are (LocalMatch.h: title, artist and length), and the songs found become a new
// private playlist in the listener's own library.
//
//     Deezer          deezer.com/.../playlist/ID or /album/ID, and its short links: Deezer's public API
//     Apple Music     music.apple.com/.../album/... (the iTunes lookup API) or /playlist/... (the page's own data)
//     YouTube Music   music.youtube.com or youtube.com playlist links (the page's own data; its first 100 songs)
//
// Spotify is asked as the signed-in app asks it (the authorization its own requests carry), on its Web API.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SGImportSource) {
    SGImportSourceNone = 0,
    SGImportSourceDeezer,
    SGImportSourceAppleMusic,
    SGImportSourceYouTube,
};

@interface SGImportLink : NSObject
@property (nonatomic) SGImportSource source;
@property (nonatomic) BOOL album;                   // an album rather than a playlist
@property (nonatomic, copy) NSString *identifier;   // the service's own ID; nil for a short link still to follow
@property (nonatomic, copy) NSURL *url;
@end

// Spotify's Web API (https://api.spotify.com/v1/...) asked as the signed-in app asks it, with a few retries on 429.
// `done` gets the answer's JSON, nil on a failure with its HTTP status and words for it. Main queue.
typedef void (^SGWebAnswer)(id json, NSInteger status, NSString *error);
void SGSpotifyWebAPI(NSString *method, NSString *address, id body, NSUInteger retries, SGWebAnswer done);

// The first link in `text` this can read, nil when there is none.
SGImportLink *SGImportLinkFrom(NSString *text);
NSString *SGImportSourceName(SGImportSource source);

@interface SGImportTrack : NSObject
@property (nonatomic, copy) NSString *title, *artist, *album;
@property (nonatomic) NSInteger seconds;            // 0 when not known
// Spotify's song for it once matched: its URI, name and artist; `sure` when names and length agree.
@property (nonatomic, copy) NSString *uri, *matchTitle, *matchArtist;
@property (nonatomic) BOOL sure, looked;
@end

#pragma mark - reading the services' answers (pure, for the harness)

// One page of Deezer's /playlist/ID/tracks, or an /album/ID answer ({title, tracks: {data}}); `next` the next page.
NSArray<SGImportTrack *> *SGImportDeezerTracks(NSDictionary *json, NSString **next);
// The iTunes lookup API's answer for an album with entity=song; `name` the album's.
NSArray<SGImportTrack *> *SGImportAppleLookupTracks(NSDictionary *json, NSString **name);
// An Apple Music playlist page: its serialized data, else its schema.org description; `name` the playlist's.
NSArray<SGImportTrack *> *SGImportAppleTracks(NSString *html, NSString **name);
// A YouTube playlist page's ytInitialData: each video's title and channel, read as song and artist.
NSArray<SGImportTrack *> *SGImportYouTubeTracks(NSString *html, NSString **name);
// "PT3M20S" -> 200.
NSInteger SGImportISODuration(NSString *text);
// Spotify's search answer ({tracks: {items}}) ranked for a song; the best when it is close enough, with `sure` set
// when it is certain; nil when nothing is.
NSDictionary *SGImportBestMatch(SGImportTrack *track, NSDictionary *searchAnswer);

#pragma mark - the network

void SGImportRead(SGImportLink *link, void (^done)(NSString *name, NSArray<SGImportTrack *> *tracks, NSString *error));
// Looks each song up in turn (a few at a time); `progress` after each, `finished` once all are done. Main queue.
void SGImportMatch(NSArray<SGImportTrack *> *tracks, void (^progress)(NSUInteger looked), void (^finished)(NSString *error));
// A new private playlist of `uris`, in order; `playlistURI` its spotify:playlist: URI. Main queue.
void SGImportCreatePlaylist(NSString *name, NSString *description, NSArray<NSString *> *uris,
                            void (^done)(NSString *playlistURI, NSString *error));

// Mod Settings > Import a playlist.
UIViewController *SGPlaylistImportPage(void);
