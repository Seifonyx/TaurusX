// The Radio and Podcasts pages (VSListenPages.m), opened from Vesper's settings and from a tab whose link is
// vesper:radio or vesper:podcasts.
#import <UIKit/UIKit.h>

UIViewController *VSRadioPage(void);
UIViewController *VSPodcastsPage(void);
// For vesper:radio and vesper:podcasts: the page to open, nil for any other link.
UIViewController *VSListenPageForLink(NSString *link);
// Whether the link is one of those (without making the page).
BOOL VSIsListenLink(NSString *link);
