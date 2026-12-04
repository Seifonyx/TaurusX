// The Save Lyrics item of the player's ⋯ and of a playlist's or album's ⋯ (LyricsDownload.h), and the page a view
// is on. Main thread.
#import <UIKit/UIKit.h>

// "Save Lyrics of This Playlist" (Album, Liked Songs) for the context; "Stop Saving Lyrics" while it runs. nil for
// a context that is none of them.
UIAction *SGLyricsDownloadAction(NSString *contextURI);
// The Spotify link of the page `view` is on (spotify:playlist:…), from its controllers' spt_pageURI; nil for none.
NSString *SGPageURIOf(UIView *view);
