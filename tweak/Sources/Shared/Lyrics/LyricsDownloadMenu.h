// The Save Lyrics item of the player's ⋯ and of a playlist's or album's ⋯ (LyricsDownload.h), and the page a view
// is on. Main thread.
#import <UIKit/UIKit.h>

// "Save Lyrics" for the context ("Update Saved Lyrics" once saved), with what it is doing under it; "Stop Saving
// Lyrics" while it saves or waits. nil for a context that is not a playlist, album or Liked Songs.
UIAction *SGLyricsDownloadAction(NSString *contextURI);
// The Spotify link of the page `view` is on (spotify:playlist:…), from its controllers' spt_pageURI; nil for none.
NSString *SGPageURIOf(UIView *view);
