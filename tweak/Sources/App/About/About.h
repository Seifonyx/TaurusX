// About: the latest Taurus release on GitHub, checked silently and cached for six hours.
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

// On: the update check also finds pre-releases, the test builds every push publishes before a build is confirmed
// on a device and released to everyone. Off by default; for the developer's own phone.
extern NSString *const SGKeyUpdateTestBuilds;
extern NSString *const SGUpdateCheckedNotification;   // on the main thread, after a check ends either way

// The latest stable GitHub release.
@interface SGUpdateRelease : NSObject
@property (nonatomic, copy) NSString *version;   // without the tag's v
@property (nonatomic, copy) NSString *url;       // the release page
// TaurusX: the release's files, installed in place by SGUpdateInstall; nil when the release has none.
@property (nonatomic, copy) NSString *dylibURL;  // spotifyglass.dylib
@property (nonatomic, copy) NSString *fixesURL;  // TaurusFixes.dylib
@property (nonatomic, copy) NSString *tweakURL;  // TaurusX.dylib, the same library for the Tweaks folder
@property (nonatomic, copy) NSString *notes;     // the release's notes, Markdown (whats-new.md's section for it)
@property (nonatomic) BOOL testBuild;            // a pre-release, found only with Test builds on
@property (nonatomic) long long size;            // the library's download size in bytes; 0 when unknown
@property (nonatomic, copy) NSString *date;      // when it was published, ISO 8601
// Every release newer than this build, newest first, this one among them: {version, date, notes, test}, up to 10.
@property (nonatomic, copy) NSArray<NSDictionary *> *history;
@end

SGUpdateRelease *SGUpdateNewestRelease(void);
// A release's notes as sections, [{title, items}] ("### New" and "- " items, as whats-new.md writes them), and every
// version in `history` (newest first) as What's New text for the update sheet.
NSArray<NSDictionary *> *SGUpdateNoteSections(NSString *markdown);
NSAttributedString *SGUpdateNotesText(NSArray<NSDictionary *> *history, UIColor *accent);
NSString *SGUpdateVersion(void);  // nil unless GitHub has a release newer than this build
// What Settings' Update row says: "Install 0.60.6.64" when there is a newer build, "Checking…" while a check runs,
// else this build's number and "up to date".
NSString *SGUpdateRowText(BOOL checking);
void SGCheckForUpdate(void);
// TaurusX: a sheet with the newest release and its notes; its Install downloads the release's files and puts them in
// place of the loaded ones (the old kept as .bak). Takes effect the next time Spotify opens.
void SGUpdateInstall(void);
// LiveContainer: the Tweaks folder's libraries signed here with its certificate, then Spotify opened again (Update.m).
void SGSignTweaksAndRestart(NSArray<NSString *> *paths);
void SGOfferTweakRepairOnce(void);   // at launch: offers it for a library of the folder that did not load
UIViewController *SGLicensesPage(void); // Licenses.m: the mod's license and the third-party ones it ships

extern NSString *const SGSigningHelpURL;
NSString *SGSigningAppIdentifier(void);      // App ID without the team prefix, nil if unreadable
BOOL SGSigningOpensFromLockScreen(void);     // YES when unreadable, so a build that works stays quiet
SGModRow *SGSigningWarningRow(void);          // nil while the signature is sound
void SGCheckSigningOnce(void);
void SGShowSigningFixIfPending(void);   // the sheet the tour held back, if any
// The Misc switch (App/ModSettings.x) hides both the settings banner and the once-per-signature alert.
#define SGKeyHideSigningWarning @"spotifyglass.hide.signingWarning"

void SGExportSettings(void);
void SGImportSettings(void);

// AppIcon.m: the row that opens the list of app icons, nil in a build without them (scripts/app-icons.sh).
SGModRow *SGAppIconRow(void);

UIViewController *SGAboutPage(void);   // the Mod page
UIViewController *SGDeviceLogsPage(void);
// The same page for other text: its title, and what it shows (read again on refresh).
UIViewController *SGTextLogPage(NSString *title, NSString *(^source)(void));
// CloseLog.m: after Vesper closed unexpectedly while on screen, offers that session's log once, a few seconds after
// launch (About > Ask after an unexpected close); and About's rows for it and the stutter log.
void SGOfferCloseLogOnce(void);
NSArray<SGModRow *> *SGDiagnosticsRows(void);
