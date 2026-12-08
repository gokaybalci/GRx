// Chat clutter and links: hide call and Blend buttons, open web links in the browser.
#import "IGT.h"

@interface IGDirectThreadCallButtonsComponent : NSObject @end
@interface IGDirectThreadBlendButtonController : NSObject @end
@interface IGBrowserController : NSObject @end

// Hide instead of returning nil: Swift callers treat these items as non-optional.
static UIBarButtonItem *IGTHideCallItem(UIBarButtonItem *item) {
    if (![item isKindOfClass:UIBarButtonItem.class]) return item;
    BOOL hide = IGTFlag(@"hideChatCallButtons");
    if (@available(iOS 16.0, *)) item.hidden = hide;
    item.customView.hidden = hide; // custom navigation bars may ignore item.hidden
    return item;
}

%group CallButtons
%hook IGDirectThreadCallButtonsComponent
// 458 has two layouts: separate audio/video items (createCallingButtons) or one phone item with a menu
// (consolidatedCallingButton). The thread's navigation orchestrator picks one, so hide both.
- (id)createCallingButtons {
    id buttons = %orig;
    if (IGTFlag(@"hideChatCallButtons") && [buttons isKindOfClass:NSArray.class]) return @[];
    return buttons;
}
- (id)createCallingButtonsForUGCPersona {
    id buttons = %orig;
    if (IGTFlag(@"hideChatCallButtons") && [buttons isKindOfClass:NSArray.class]) return @[];
    return buttons;
}
- (UIBarButtonItem *)consolidatedCallingButton {
    return IGTHideCallItem(%orig);
}
- (UIBarButtonItem *)aiAgentCallingButton {
    return IGTHideCallItem(%orig);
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
    Class calls = objc_getClass("IGDirectThreadCallButtonsComponent");
    if (IGTCanHook(calls, @selector(createCallingButtons), @"hide call buttons")
        && IGTCanHook(calls, @selector(createCallingButtonsForUGCPersona), @"hide call buttons")
        && IGTCanHook(calls, @selector(consolidatedCallingButton), @"hide call buttons")
        && IGTCanHook(calls, @selector(aiAgentCallingButton), @"hide call buttons")) %init(CallButtons);
    if (IGTCanHook(objc_getClass("IGDirectThreadBlendButtonController"), @selector(blendBarButtonItem), @"hide Blend"))
        %init(Blend);
    if (IGTCanHook(objc_getClass("IGBrowserController"),
                   @selector(presentBrowserWithBrowserSession:viewController:presentingPanGesture:forceFreshLoad:), @"open links in browser"))
        %init(Links);
}
