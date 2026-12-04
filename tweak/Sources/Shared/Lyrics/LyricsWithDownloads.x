// Spotify's own Download button, on a playlist, album or Liked Songs, saves the page's lyrics too (LyricsDownload.h),
// so what is downloaded to play offline has its lyrics offline as well. A page whose button already says Downloaded
// (downloaded before this) has the lyrics it is missing saved when it is opened. Only the tap and the button's state
// are read: what the button does, and Spotify's downloading, are left as they are. Settings > Lyrics > Offline > Save with downloads turns it off.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/LyricsDownload.h"

static NSString *pageURIOf(UIView *view) {
    for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class] || ![responder respondsToSelector:@selector(spt_pageURI)]) continue;
        id uri = [(id)responder performSelector:@selector(spt_pageURI)];
        NSString *text = [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : [uri isKindOfClass:NSString.class] ? uri : nil;
        if (text.length) return text;
    }
    return nil;
}

// Before the tap is handled: the button's identifier still says what it was, so a tap that starts a download is told
// from one that removes it.
static void downloadTapped(UIControl *control) {
    NSString *identifier = control.accessibilityIdentifier;
    if (![identifier hasPrefix:@"DownloadButton.Granular."] || !SGFlag(SGKeyLyricsWithDownloads, YES)) return;
    NSString *page = pageURIOf(control);
    NSString *context = SGLyricsDownloadContextForTap(identifier, page);
    SGLog(@"lyrics download: Spotify's download tapped (%@) on %@, %@", identifier, page ?: @"no page",
          context ? @"saving its lyrics" : @"nothing to save");
    if (context) SGLyricsDownloadStart(context);
}

// The button says Downloaded on a page: once it is on screen (its page is known then), the page's missing lyrics.
static void downloadedShown(UIControl *control) {
    if (!SGFlag(SGKeyLyricsWithDownloads, YES)) return;
    __weak UIControl *weakControl = control;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIControl *shown = weakControl;
        if (!shown.window) return;
        NSString *context = SGLyricsDownloadContextShown(shown.accessibilityIdentifier, pageURIOf(shown));
        if (context) SGLyricsDownloadCatchUp(context);
    });
}

%hook UIControl
- (void)setAccessibilityIdentifier:(NSString *)identifier {
    BOOL changed = ![identifier isEqual:self.accessibilityIdentifier];
    %orig;
    if (changed && [identifier isEqualToString:@"DownloadButton.Granular.Downloaded"]) downloadedShown(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window && [self.accessibilityIdentifier isEqualToString:@"DownloadButton.Granular.Downloaded"]) downloadedShown(self);
}

- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    if ([self.accessibilityIdentifier hasPrefix:@"DownloadButton.Granular."]) downloadTapped(self);
    %orig;
}
%end
