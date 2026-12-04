// Lyrics kept on the phone for a whole playlist, album or Liked Songs, so they show with no connection: in the
// player, on the Lyrics card and on the lock screen. Each song's lyrics are asked for as when it plays (spclient, or
// the chosen sources), one song at a time, and written where saved lyrics are read from (KaraokeSource.x).
//
// The songs are read from Spotify's Web API as the signed-in app asks it (PlaylistImport.h's SGSpotifyWebAPI).
// Started from the player's ⋯ (Save Lyrics Offline, for what is playing) or Settings > Lyrics > Offline.
// Threading: main queue.
#import <Foundation/Foundation.h>

extern NSNotificationName const SGLyricsDownloadDidChangeNotification;

// What a context is, for the action's title: "Playlist", "Album" or "Liked Songs"; nil for anything else.
NSString *SGLyricsDownloadKind(NSString *contextURI);
// The Web API address of the context's first page of songs; nil for one it cannot read.
NSString *SGLyricsDownloadFirstPage(NSString *contextURI);
// The track IDs in one page of the Web API's answer (a playlist's, an album's or Liked Songs'), and its next page.
NSArray<NSString *> *SGLyricsDownloadTrackIDsIn(id json, NSString **next);

// Saves the lyrics of every song in the context; one run at a time (a second start while one runs is ignored).
void SGLyricsDownloadStart(NSString *contextURI);
void SGLyricsDownloadCancel(void);
BOOL SGLyricsDownloading(void);
// The run's progress or outcome for this context ("12 of 80", "Saved 78 of 80"), nil for none.
NSString *SGLyricsDownloadStatusFor(NSString *contextURI);
