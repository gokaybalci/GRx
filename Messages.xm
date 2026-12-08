// Chat clutter and links: hide call and Blend buttons, open web links in the browser.
#import "IGT.h"

@interface IGDirectThreadCallButtonsCoordinator : NSObject @end
@interface IGDirectThreadBlendButtonController : NSObject @end
@interface IGBrowserController : NSObject @end

%group CallButtons
%hook IGDirectThreadCallButtonsCoordinator
// Same as Regram: with no coordinator, the thread header has no call buttons (or call menu) to show.
- (id)initWithDelegate:(id)delegate videoCallIcon:(NSUInteger)video audioCallIcon:(NSUInteger)audio {
    return IGTFlag(@"hideChatCallButtons") ? nil : %orig;
}
- (id)initWithDelegate:(id)delegate {
    return IGTFlag(@"hideChatCallButtons") ? nil : %orig;
}
%end
%end

%group Blend
%hook IGDirectThreadBlendButtonController
- (UIBarButtonItem *)blendBarButtonItem {
    UIBarButtonItem *item = %orig;
    // Hide instead of returning nil: callers may put the item straight into an array.
    if (@available(iOS 16.0, *)) item.hidden = IGTFlag(@"hideBlendButton");
    return item;
}
%end
%end

%group Links
%hook IGBrowserController
- (void)presentBrowserWithBrowserSession:(id)session viewController:(id)vc presentingPanGesture:(id)pan forceFreshLoad:(BOOL)fresh {
    NSURLRequest *request = [session respondsToSelector:@selector(urlRequest)] ? [session performSelector:@selector(urlRequest)] : nil;
    NSURL *url = [request isKindOfClass:NSURLRequest.class] ? request.URL : nil;
    BOOL web = [url.scheme isEqualToString:@"http"] || [url.scheme isEqualToString:@"https"];
    if (IGTFlag(@"openLinksInBrowser") && web) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        return;
    }
    %orig;
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    Class calls = objc_getClass("IGDirectThreadCallButtonsCoordinator");
    if (IGTCanHook(calls, @selector(initWithDelegate:videoCallIcon:audioCallIcon:), @"hide call buttons")
        && IGTCanHook(calls, @selector(initWithDelegate:), @"hide call buttons")) %init(CallButtons);
    if (IGTCanHook(objc_getClass("IGDirectThreadBlendButtonController"), @selector(blendBarButtonItem), @"hide Blend"))
        %init(Blend);
    if (IGTCanHook(objc_getClass("IGBrowserController"),
                   @selector(presentBrowserWithBrowserSession:viewController:presentingPanGesture:forceFreshLoad:), @"open links in browser"))
        %init(Links);
}
