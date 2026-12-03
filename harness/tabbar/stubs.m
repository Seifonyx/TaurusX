// What the harness does not compile: the accent hook (SGRAccent.x), the repaint hook (SGRRepaint.x), the
// tab bar's composition (Navbar.x) and Mod Settings. Spotify's order of tabs stays as the mock has it.
#import <UIKit/UIKit.h>

UIColor *SGRAccentColor(void) { return nil; }
__weak UIView *sgr_nowPlayingRoot = nil;
__weak UIView *sgr_nowPlayingCard = nil;
__weak UIView *sgr_lyricsPageRoot = nil;
__weak UIView *sgr_playlistRoot = nil;
__weak UIView *sgr_albumRoot = nil;
__weak UIView *sgr_artistRoot = nil;

void SGRComposeTabBar(UIView *tabBar) {}
void SGRLogTabBarRow(UIView *tabBar) {}
void SGOpenModSettings(UIView *source) {}

// Added 3 December when the harness joined CI: what the tab bar and the now playing bar reach for that this harness
// does not compile (the mod's tab layout and icons, the cover and local-file parts). Spotify's own tabs only, no covers.
NSString *const SGRNavbarURI = @"uri";
NSString *const SGRNavbarIcon = @"icon";
NSString *const SGRNavbarIconSet = @"iconSet";
NSArray<NSDictionary *> *SGRNavbarLayout(void) { return nil; }
NSString *const SGTabIconSetSymbols = @"symbols";
UIView *SGTabIconView(NSString *name, BOOL symbol, UIColor *color) { return nil; }
void SGRRefreshTabBar(void) {}
NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"spotifyglass.redesign.nowPlayingArtworkDidChange";
UIImage *SGRNowPlayingArtwork(NSString **trackURI, NSString **identity) { return nil; }
NSUInteger SGShowCoverInBar(UIView *root, UIImage *cover, NSUInteger *removed) { return 0; }
BOOL SGShowInterimBarCover(UIView *root, NSString *title) { return NO; }
NSString *SGTrackArtworkCoverPath(NSDictionary<NSString *, id> *edit) { return nil; }
NSDictionary<NSString *, id> *SGTrackEditFor(NSString *uri, NSString *albumURI) { return nil; }
NSString *SGURIString(id uri) { return nil; }
@class SPTPlayerState;
NSString *const SGRNavbarID = @"id";
NSString *SGRNavbarDefaultIcon(NSString *stockID) { return nil; }
BOOL SGRNavbarEntryHasCustomIcon(NSDictionary *entry) { return NO; }
void SGAddPlayerStateObserver(id observer) {}
SPTPlayerState *SGPlayerState(void) { return nil; }
id SGKaraokePlayer(void) { return nil; }
CFTimeInterval SGPlayerTransitionEnds(void) { return 0; }
NSString *const SGPlayerTransitionNotification = @"spotifyglass.playerTransition";
NSNotificationName const SGLocalFileEditsDidChangeNotification = @"spotifyglass.localFiles.editsDidChange";
BOOL SGIsMarkedCover(UIImage *image) { return NO; }
UIImage *SGMarkedCover(UIImage *image) { return image; }

// The bar's sung line (BarLyricLine.m): no song has lyrics here, so the artist always shows.
NSString *SGKaraokePlayingTrack(void) { return nil; }
NSArray *SGKaraokeLinesForTrack(NSString *trackID) { return nil; }
NSInteger SGKaraokePositionMs(void) { return -1; }
NSString *SGRLyricsPeekLine(NSArray *lines, NSInteger positionMs) { return nil; }
