#import "LastFM.h"
#import <AuthenticationServices/AuthenticationServices.h>
#import <Security/Security.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Player/PlayerState.h"

static NSString *const kService = @"spotifyglass.lastfm";
static NSString *const kAPI = @"https://ws.audioscrobbler.com/2.0/";
static NSString *const kCallbackScheme = @"vesper-lastfm";
static const NSUInteger kMostQueued = 500, kBatch = 50;
// How often the player is read while a song plays.
static const NSTimeInterval kReadEvery = 5;
static NSNotificationName const SGLastFMDidChangeNotification = @"spotifyglass.lastfm.changed";

#pragma mark - the Keychain

static NSMutableDictionary *query(NSString *account) {
    return [@{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
              (__bridge id)kSecAttrService: kService,
              (__bridge id)kSecAttrAccount: account} mutableCopy];
}

static NSString *secret(NSString *account) {
    NSMutableDictionary *ask = query(account);
    ask[(__bridge id)kSecReturnData] = @YES;
    ask[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef data = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)ask, &data) != errSecSuccess || !data) return nil;
    NSString *value = [[NSString alloc] initWithData:(__bridge_transfer NSData *)data encoding:NSUTF8StringEncoding];
    return value.length ? value : nil;
}

static BOOL keep(NSString *account, NSString *value) {
    SecItemDelete((__bridge CFDictionaryRef)query(account));
    if (!value.length) return YES;
    NSMutableDictionary *item = query(account);
    item[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)item, NULL) == errSecSuccess;
}

static void told(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGLastFMDidChangeNotification object:nil];
    });
}

BOOL SGLastFMConnected(void) {
    return secret(@"session") && secret(@"apiKey") && secret(@"secret");
}

#pragma mark - the queue

NSArray<SGLastFMPlay *> *SGLastFMQueued(void) {
    NSMutableArray<SGLastFMPlay *> *plays = [NSMutableArray array];
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyLastFMQueue];
    if (![stored isKindOfClass:NSArray.class]) return plays;
    for (NSDictionary *entry in stored) {
        SGLastFMPlay *play = [SGLastFMPlay playWithDictionary:entry];
        if (play) [plays addObject:play];
    }
    return plays;
}

static void storeQueue(NSArray<SGLastFMPlay *> *plays) {
    NSMutableArray *entries = [NSMutableArray arrayWithCapacity:plays.count];
    for (SGLastFMPlay *play in plays) [entries addObject:[play dictionary]];
    [NSUserDefaults.standardUserDefaults setObject:entries forKey:SGKeyLastFMQueue];
}

void SGLastFMEnqueue(SGLastFMPlay *play) {
    if (!play) return;
    NSMutableArray<SGLastFMPlay *> *plays = [SGLastFMQueued() mutableCopy];
    [plays addObject:play];
    while (plays.count > kMostQueued) [plays removeObjectAtIndex:0];
    storeQueue(plays);
}

#pragma mark - calls

static NSString *escaped(NSString *text) {
    NSMutableCharacterSet *allowed = [NSCharacterSet.alphanumericCharacterSet mutableCopy];
    [allowed addCharactersInString:@"-._~"];
    return [text stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

static NSString *body(NSDictionary<NSString *, NSString *> *parameters) {
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *name in parameters) [pairs addObject:[NSString stringWithFormat:@"%@=%@", escaped(name), escaped(parameters[name])]];
    return [pairs componentsJoinedByString:@"&"];
}

// A signed call; `done` on the main queue with Last.fm's JSON, or nil and what went wrong.
static void call(NSDictionary<NSString *, NSString *> *parameters, BOOL post, void (^done)(NSDictionary *json, NSString *problem)) {
    NSString *key = secret(@"apiKey"), *shared = secret(@"secret");
    if (!key || !shared) {
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(nil, @"no API key"); });
        return;
    }
    NSMutableDictionary<NSString *, NSString *> *signedParameters = [parameters mutableCopy];
    signedParameters[@"api_key"] = key;
    NSString *session = secret(@"session");
    if (session && ![parameters[@"method"] hasPrefix:@"auth."]) signedParameters[@"sk"] = session;
    signedParameters[@"api_sig"] = SGLastFMSignature(signedParameters, shared);
    signedParameters[@"format"] = @"json";
    NSMutableURLRequest *request;
    if (post) {
        request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kAPI]];
        request.HTTPMethod = @"POST";
        [request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
        request.HTTPBody = [body(signedParameters) dataUsingEncoding:NSUTF8StringEncoding];
    } else {
        request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@?%@", kAPI, body(signedParameters)]]];
    }
    request.timeoutInterval = 20;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (![json isKindOfClass:NSDictionary.class]) json = nil;
        NSString *problem = error ? error.localizedDescription : !json ? @"no answer" :
                            json[@"error"] ? [NSString stringWithFormat:@"%@ (%@)", json[@"message"] ?: @"error", json[@"error"]] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (done) done(problem ? nil : json, problem);
        });
    }] resume];
}

static BOOL sg_sending;

// Sends what waits, 50 at a time; what Last.fm turned down for good (its error 6, 7, 13) is dropped with a note.
static void sendQueued(void) {
    if (sg_sending || !SGLastFMConnected()) return;
    NSArray<SGLastFMPlay *> *plays = SGLastFMQueued();
    if (!plays.count) return;
    NSArray<SGLastFMPlay *> *batch = [plays subarrayWithRange:NSMakeRange(0, MIN(plays.count, kBatch))];
    sg_sending = YES;
    call(SGLastFMScrobbleParameters(batch), YES, ^(NSDictionary *json, NSString *problem) {
        sg_sending = NO;
        if (problem) {
            SGLog(@"last.fm: %lu scrobble(s) wait: %@", (unsigned long)batch.count, problem);
            return;
        }
        NSMutableArray<SGLastFMPlay *> *left = [SGLastFMQueued() mutableCopy];
        NSUInteger sent = MIN(batch.count, left.count);
        [left removeObjectsInRange:NSMakeRange(0, sent)];
        storeQueue(left);
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults setInteger:[defaults integerForKey:SGKeyLastFMSent] + (NSInteger)sent forKey:SGKeyLastFMSent];
        SGLog(@"last.fm: %lu scrobble(s) sent, %lu wait", (unsigned long)sent, (unsigned long)left.count);
        told();
        if (left.count) sendQueued();
    });
}

#pragma mark - following the player

@interface SGLastFMFollower : NSObject <SGPlayerStateObserver>
@property (nonatomic, strong) SGLastFMScrobbler *scrobbler;
@property (nonatomic, strong) NSTimer *timer;
@end

@implementation SGLastFMFollower

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _scrobbler = [SGLastFMScrobbler new];
    _scrobbler.started = ^(SGLastFMPlay *play) {
        NSMutableDictionary *parameters = [@{@"method": @"track.updateNowPlaying", @"artist": play.artist, @"track": play.track} mutableCopy];
        if (play.album.length) parameters[@"album"] = play.album;
        if (play.duration > 0) parameters[@"duration"] = [NSString stringWithFormat:@"%ld", lround(play.duration)];
        call(parameters, YES, ^(NSDictionary *json, NSString *problem) {
            if (problem) SGLog(@"last.fm: now playing not sent: %@", problem);
        });
    };
    _scrobbler.counted = ^(SGLastFMPlay *play) {
        SGLog(@"last.fm: \"%@\" by %@ counted", play.track, play.artist);
        SGLastFMEnqueue(play);
        sendQueued();
    };
    return self;
}

- (void)read {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *track = state.track;
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    NSString *album = [metadata[@"album_title"] isKindOfClass:NSString.class] ? metadata[@"album_title"] : nil;
    BOOL playing = state.isPlaying && !state.isPaused;
    double position = state.isPaused ? state.positionAsOfTimestamp : state.position;
    [self.scrobbler noteURI:SGURIString(track.URI) track:track.trackTitle artist:track.artistName album:album
                   duration:state.duration position:position playing:playing now:NSDate.date.timeIntervalSince1970];
    // Read while something plays; at rest, each change of state reads it.
    if (playing && !self.timer) {
        __weak SGLastFMFollower *weakSelf = self;
        self.timer = [NSTimer scheduledTimerWithTimeInterval:kReadEvery repeats:YES block:^(NSTimer *timer) { [weakSelf read]; }];
        self.timer.tolerance = 1;
    } else if (!playing && self.timer) {
        [self.timer invalidate];
        self.timer = nil;
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!SGFlag(SGKeyLastFMScrobble, YES) || !SGLastFMConnected()) return;
    [self read];
}

@end

static SGLastFMFollower *sg_follower;

void SGLastFMStart(void) {
    if (sg_follower) return;
    sg_follower = [SGLastFMFollower new];
    SGAddPlayerStateObserver(sg_follower);
    // What waited from the last time goes once the app is up and on the network.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ sendQueued(); });
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillEnterForegroundNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { sendQueued(); }];
    SGLog(@"last.fm: following the player, %@, %lu waiting", SGLastFMConnected() ? @"connected" : @"not connected",
          (unsigned long)SGLastFMQueued().count);
}

#pragma mark - connecting

@interface SGLastFMSignIn : NSObject <ASWebAuthenticationPresentationContextProviding>
@property (nonatomic, strong) ASWebAuthenticationSession *session;
@end

@implementation SGLastFMSignIn
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (ASPresentationAnchor)presentationAnchorForWebAuthenticationSession:(ASWebAuthenticationSession *)session {
    UIWindow *window = SGTopController().view.window;
    if (window) return window;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *candidate in ((UIWindowScene *)scene).windows) if (candidate.isKeyWindow) return candidate;
    }
    return [UIWindow new];
}
#pragma clang diagnostic pop
@end

static SGLastFMSignIn *sg_signIn;

static void say(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void finishSignIn(NSString *token) {
    call(@{@"method": @"auth.getSession", @"token": token}, NO, ^(NSDictionary *json, NSString *problem) {
        NSDictionary *session = [json[@"session"] isKindOfClass:NSDictionary.class] ? json[@"session"] : nil;
        NSString *key = [session[@"key"] isKindOfClass:NSString.class] ? session[@"key"] : nil;
        if (!key.length) {
            SGLog(@"last.fm: no session: %@", problem ?: @"no key in the answer");
            say(@"Last.fm", [NSString stringWithFormat:@"Last.fm did not connect: %@", problem ?: @"it gave no session"]);
            return;
        }
        keep(@"session", key);
        NSString *name = [session[@"name"] isKindOfClass:NSString.class] ? session[@"name"] : @"";
        [NSUserDefaults.standardUserDefaults setObject:name forKey:SGKeyLastFMUser];
        SGLog(@"last.fm: connected as %@", name);
        SGLastFMStart();
        told();
        sendQueued();
    });
}

static void openSignIn(void) {
    NSString *key = secret(@"apiKey");
    NSString *address = [NSString stringWithFormat:@"https://www.last.fm/api/auth/?api_key=%@&cb=%@", escaped(key),
                         escaped([kCallbackScheme stringByAppendingString:@"://auth"])];
    sg_signIn = [SGLastFMSignIn new];
    // The callback form that takes an ASWebAuthenticationSessionCallback is iOS 17.4 and later; this build reaches 16.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    sg_signIn.session = [[ASWebAuthenticationSession alloc] initWithURL:[NSURL URLWithString:address] callbackURLScheme:kCallbackScheme
                                                      completionHandler:^(NSURL *callback, NSError *error) {
        NSString *token = nil;
        for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:callback resolvingAgainstBaseURL:NO].queryItems) {
            if ([item.name isEqualToString:@"token"]) token = item.value;
        }
        sg_signIn = nil;
        if (!token.length) {
            SGLog(@"last.fm: sign-in ended without a token (%@)", error.localizedDescription ?: @"no error");
            return;
        }
        finishSignIn(token);
    }];
#pragma clang diagnostic pop
    sg_signIn.session.presentationContextProvider = sg_signIn;
    [sg_signIn.session start];
}

static NSString *trimmed(NSString *text) {
    NSMutableCharacterSet *around = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
    [around addCharactersInString:@"\"'“”‘’"];
    return [text stringByTrimmingCharactersInSet:around];
}

// Asks for the account's API key and shared secret, then opens Last.fm's sign-in.
static void askToConnect(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Connect Last.fm"
        message:@"Create an API account at last.fm/api/account/create (any name, no callback needed), then enter its API key and shared secret. They stay in this iPhone's Keychain."
        preferredStyle:UIAlertControllerStyleAlert];
    __weak UIAlertController *weakAlert = alert;
    for (NSString *placeholder in @[@"API key", @"Shared secret"]) {
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder = placeholder;
            field.secureTextEntry = [placeholder isEqualToString:@"Shared secret"];
            field.autocorrectionType = UITextAutocorrectionTypeNo;
            field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.text = secret([placeholder isEqualToString:@"API key"] ? @"apiKey" : @"secret");
        }];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"Continue" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *key = trimmed(weakAlert.textFields[0].text), *shared = trimmed(weakAlert.textFields[1].text);
        if (key.length != 32 || shared.length != 32) {
            say(@"Last.fm", @"The API key and the shared secret are 32 letters and digits each, as Last.fm shows them.");
            return;
        }
        keep(@"apiKey", key);
        keep(@"secret", shared);
        openSignIn();
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void disconnect(void) {
    keep(@"session", nil);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyLastFMUser];
    SGLog(@"last.fm: disconnected");
    told();
}

NSArray<SGModRow *> *SGLastFMRows(void) {
    SGModRow *account = SGStatActionRow(@"Last.fm", @"Send what you play to your Last.fm profile", ^NSString *{
        NSString *user = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyLastFMUser];
        return SGLastFMConnected() ? (user.length ? user : @"Connected") : @"Connect";
    }, ^{
        if (!SGLastFMConnected()) {
            askToConnect();
            return;
        }
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Last.fm" message:nil
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Send waiting scrobbles" style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) { sendQueued(); }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Disconnect" style:UIAlertActionStyleDestructive
                                                handler:^(UIAlertAction *action) { disconnect(); }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [SGTopController() presentViewController:sheet animated:YES completion:nil];
    });
    account.refreshOn = SGLastFMDidChangeNotification;
    SGModRow *scrobble = SGSwitchRow(@"Scrobble", @"Half a song, or four minutes, counts as a listen", SGKeyLastFMScrobble);
    SGModRow *sent = SGStatRow(@"Scrobbled", ^NSString *{
        NSInteger count = [NSUserDefaults.standardUserDefaults integerForKey:SGKeyLastFMSent];
        NSUInteger waiting = SGLastFMQueued().count;
        return waiting ? [NSString stringWithFormat:@"%ld, %lu waiting", (long)count, (unsigned long)waiting] : @(count).stringValue;
    });
    sent.refreshOn = SGLastFMDidChangeNotification;
    return @[account, scrobble, sent];
}
