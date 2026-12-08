// Chat clutter and links: hide call and Blend buttons, open web links in the browser.
#import "IGT.h"

@interface IGDirectThreadCallButtonsComponent : NSObject @end
@interface IGDirectThreadBlendButtonController : NSObject @end
@interface IGBrowserController : NSObject @end

%group CallButtons
%hook IGDirectThreadCallButtonsComponent
// 458 builds the header's audio/video bar items here; the coordinator's hasVideoCallButton only reports them.
- (id)createCallingButtons {
    id buttons = %orig;
    if (IGTFlag(@"hideChatCallButtons") && [buttons isKindOfClass:NSArray.class]) return @[];
    return buttons;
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
    if (IGTCanHook(objc_getClass("IGDirectThreadCallButtonsComponent"), @selector(createCallingButtons), @"hide call buttons"))
        %init(CallButtons);
    if (IGTCanHook(objc_getClass("IGDirectThreadBlendButtonController"), @selector(blendBarButtonItem), @"hide Blend"))
        %init(Blend);
    if (IGTCanHook(objc_getClass("IGBrowserController"),
                   @selector(presentBrowserWithBrowserSession:viewController:presentingPanGesture:forceFreshLoad:), @"open links in browser"))
        %init(Links);
}
