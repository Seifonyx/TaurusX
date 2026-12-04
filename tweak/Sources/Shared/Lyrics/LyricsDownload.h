// Lyrics kept on the phone for a whole playlist, album or Liked Songs, so they show with no connection: in the
// player, on the Lyrics card and on the lock screen. Each song's lyrics are asked for as when it plays (spclient, or
// the chosen sources), one song at a time, and written where saved lyrics are read from (KaraokeSource.x).
//
// The songs are read from Spotify's Web API as the signed-in app asks it (PlaylistImport.h's SGSpotifyWebAPI).
// Started from the player's ⋯ (Save Lyrics Offline, for what is playing), Settings > Lyrics > Offline, or by Spotify's own
// Download button on a playlist, album or Liked Songs (LyricsWithDownloads.x, which only reads the tap).
// Threading: main queue.
#import <Foundation/Foundation.h>

extern NSNotificationName const SGLyricsDownloadDidChangeNotification;

// What a context is, for the action's title: "Playlist", "Album" or "Liked Songs"; nil for anything else.
NSString *SGLyricsDownloadKind(NSString *contextURI);
// The Web API address of the context's first page of songs; nil for one it cannot read.
NSString *SGLyricsDownloadFirstPage(NSString *contextURI);
// The track IDs in one page of the Web API's answer (a playlist's, an album's or Liked Songs'), and its next page.
NSArray<NSString *> *SGLyricsDownloadTrackIDsIn(id json, NSString **next);

// The context whose lyrics to save when Spotify's download button `identifier` (DownloadButton.Granular.<state>) is
// tapped on the page `pageURI`: the page, when the tap starts a download (the button said None or Error) of a playlist,
// album or Liked Songs; nil for a tap that removes one, or anything else.
NSString *SGLyricsDownloadContextForTap(NSString *identifier, NSString *pageURI);
// The context whose missing lyrics to save when a page shows Spotify's download button as `identifier`: the page, when
// the button says Downloaded (songs downloaded before Vesper saved lyrics with them), for a playlist, album or Liked Songs.
NSString *SGLyricsDownloadContextShown(NSString *identifier, NSString *pageURI);
// Whether a downloaded page's lyrics are looked over again, last done at `last` (nil for never): twice a day at most, so
// opening a page often does not read its songs from Spotify each time.
BOOL SGLyricsDownloadDue(NSDate *last, NSDate *now);
// Saves the context's missing lyrics, unless it was done lately (SGLyricsDownloadDue).
void SGLyricsDownloadCatchUp(NSString *contextURI);
#define SGKeyLyricsWithDownloads @"spotifyglass.lyrics.withDownloads"

// Each song's name and artists ("Song", "Artist, Artist") in a Web API answer: a page of a playlist, album or Liked
// Songs, or /v1/tracks?ids=.
NSDictionary<NSString *, NSArray<NSString *> *> *SGLyricsDownloadNamesIn(id json);
// The names of songs with lyrics saved, kept beside them for the Saved lyrics list; songs saved as they played are
// looked up when the list opens (SGLyricsLookUpNames), 50 at a time.
NSDictionary<NSString *, NSArray<NSString *> *> *SGLyricsSavedNames(void);
void SGLyricsRememberNames(NSDictionary<NSString *, NSArray<NSString *> *> *names);
void SGLyricsLookUpNames(NSArray<NSString *> *trackIDs, void (^done)(void));
// Forgets which contexts were looked over lately, so a downloaded page catches up again (after a clear).
void SGLyricsDownloadForgetDone(void);

// Saves the lyrics of every song in the context, one context at a time: a start while another runs waits its turn.
void SGLyricsDownloadStart(NSString *contextURI);
void SGLyricsDownloadCancel(void);
BOOL SGLyricsDownloading(void);
// The run's progress or outcome for this context ("12 of 80", "Saved 78 of 80", "Waiting"), nil for none.
NSString *SGLyricsDownloadStatusFor(NSString *contextURI);
