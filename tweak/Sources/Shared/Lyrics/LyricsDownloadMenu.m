// LyricsDownloadMenu.h says what this does.
#import "Core/SGCore.h"
#import "Shared/Lyrics/LyricsDownload.h"
#import "Shared/Lyrics/LyricsDownloadMenu.h"

UIAction *SGLyricsDownloadAction(NSString *contextURI) {
    NSString *kind = SGLyricsDownloadKind(contextURI);
    if (!kind) return nil;
    NSString *context = [contextURI copy];
    NSString *status = SGLyricsDownloadStatusFor(context);
    BOOL running = status && SGLyricsDownloading();
    NSString *title = running ? @"Stop Saving Lyrics" : [kind isEqualToString:@"Liked Songs"] ? @"Save Lyrics of Liked Songs"
                    : [NSString stringWithFormat:@"Save Lyrics of This %@", kind];
    UIAction *item = [UIAction actionWithTitle:title
                                         image:[UIImage systemImageNamed:running ? @"stop.circle" : @"text.quote"]
                                    identifier:nil
                                       handler:^(UIAction *action) {
        if (running) SGLyricsDownloadCancel();
        else SGLyricsDownloadStart(context);
    }];
    item.subtitle = status ?: @"For offline and the lock screen";
    return item;
}

NSString *SGPageURIOf(UIView *view) {
    for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class] || ![responder respondsToSelector:@selector(spt_pageURI)]) continue;
        id uri = [(id)responder performSelector:@selector(spt_pageURI)];
        NSString *text = [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : [uri isKindOfClass:NSString.class] ? uri : nil;
        if (text.length) return text;
    }
    return nil;
}
