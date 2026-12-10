// Chat themes: recolor the theme Instagram picks for a chat by rebuilding it with its own factory,
// copying every field from the original and replacing only the colors.
#import "IGT.h"

@interface IGDirectThreadThemeProvider : NSObject @end
@interface IGDirectThreadViewController : UIViewController @end

static const NSInteger kThemeBackgroundTag = 0x16C4;

static NSString *const kFactory =
    @"_themeByResolvingInterfaceStyle:themeId:composerTheme:navigationBarTheme:emphasisColor:emphasisColorInstructions:"
    @"solidSeparatorColor:incomingMessageBorderColor:outgoingMessageBorderColor:primaryTextColor:secondaryTextColor:"
    @"incomingMessageTextColor:outgoingMessageTextColor:threadBackgroundColor:navigationBarTintColor:reactionPillColor:"
    @"shhModeInterleavedBackgroundColor:loadingMessageBubbleColor:backgroundImageBottomGradientColor:nullStateButtonStyle:"
    @"incomingMessageBubbleTheme:outgoingMessageBubbleTheme:coveredIncomingMessageBubbleTheme:"
    @"outgoingMessageColoredBubbleTheme:quotedIncomingMessageBubbleTheme:quotedOutgoingMessageBubbleTheme:"
    @"unseenMessageBubbleTheme:nonMessageCellTheme:applyEmphasisColorInstructionsTintToUnseenVMIcon:"
    @"applyEmphasisColorBorderToUnseenKeepInChatMessage:canDisplayBorderOnVisualMessageTombstones:bubbleCornerRadius:"
    @"groupedBubbleCornerRadius:threadBackgroundImageSpecifier:threadBackgroundVideo:threadBackgroundVideoCoverPhoto:themeType:";

static NSMapTable *gThemeCache; // original theme -> recolored theme
static BOOL gGaveUp;            // a getter is missing on this version: stop trying until relaunch

// Getter name for each factory argument ("_themeByResolvingInterfaceStyle" -> "interfaceStyle").
static NSArray<NSString *> *IGTArgNames(void) {
    NSMutableArray *names = [[kFactory componentsSeparatedByString:@":"] mutableCopy];
    [names removeLastObject];
    names[0] = @"interfaceStyle";
    return names;
}

static NSDictionary *IGTThemeOverrides(NSDictionary *colors) {
    UIColor *bg = colors[@"background"], *accent = colors[@"accent"];
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [bg getRed:&r green:&g blue:&b alpha:&a];
    BOOL darkBackground = 0.299 * r + 0.587 * g + 0.114 * b < 0.5;
    UIColor *text = darkBackground ? UIColor.whiteColor : UIColor.blackColor;
    return @{
        @"threadBackgroundColor": bg,
        @"backgroundImageBottomGradientColor": bg,
        @"emphasisColor": accent,
        @"navigationBarTintColor": accent,
        @"primaryTextColor": text,
        @"secondaryTextColor": [text colorWithAlphaComponent:0.6],
        // A background image or video would cover the color.
        @"threadBackgroundImageSpecifier": NSNull.null,
        @"threadBackgroundVideo": NSNull.null,
        @"threadBackgroundVideoCoverPhoto": NSNull.null,
    };
}

static id IGTRecolor(id theme, NSDictionary *colors) {
    Class cls = [theme class];
    SEL factory = NSSelectorFromString(kFactory);
    NSMethodSignature *sig = [cls respondsToSelector:factory] ? [cls methodSignatureForSelector:factory] : nil;
    NSArray<NSString *> *names = IGTArgNames();
    if (!sig || sig.numberOfArguments != names.count + 2) {
        IGTLog(@"chat theme: factory missing or changed on %@", cls);
        gGaveUp = YES;
        return nil;
    }
    NSDictionary *overrides = IGTThemeOverrides(colors);
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = cls;
    inv.selector = factory;
    NSString *current = nil;
    @try {
        for (NSUInteger i = 0; i < names.count; i++) {
            current = names[i];
            id v = overrides[current] ?: [theme valueForKey:current];
            const char *type = [sig getArgumentTypeAtIndex:i + 2];
            switch (type[0]) {
                case '@': { __unsafe_unretained id o = (v == NSNull.null) ? nil : v; [inv setArgument:&o atIndex:i + 2]; break; }
                case 'q': { long long x = [v longLongValue]; [inv setArgument:&x atIndex:i + 2]; break; }
                case 'Q': { unsigned long long x = [v unsignedLongLongValue]; [inv setArgument:&x atIndex:i + 2]; break; }
                case 'B': { BOOL x = [v boolValue]; [inv setArgument:&x atIndex:i + 2]; break; }
                case 'd': { double x = [v doubleValue]; [inv setArgument:&x atIndex:i + 2]; break; }
                default: @throw [NSException exceptionWithName:@"IGTType" reason:@(type) userInfo:nil];
            }
        }
        [inv invoke];
    } @catch (NSException *e) {
        // Log what this Instagram version calls its getters so the key list can be fixed.
        unsigned int n = 0;
        Method *methods = class_copyMethodList(cls, &n);
        NSMutableArray *sels = [NSMutableArray array];
        for (unsigned int i = 0; i < n; i++) [sels addObject:NSStringFromSelector(method_getName(methods[i]))];
        free(methods);
        IGTLog(@"chat theme: can't read '%@' (%@); %@ methods: %@", current, e.reason, cls, sels);
        gGaveUp = YES;
        return nil;
    }
    __unsafe_unretained id result = nil;
    [inv getReturnValue:&result];
    return result;
}

static id IGTThemed(id theme) {
    NSDictionary *colors = IGTChatThemeColors();
    if (!colors || !theme || gGaveUp) return theme;
    id cached = [gThemeCache objectForKey:theme];
    if (cached) return cached;
    id recolored = IGTRecolor(theme, colors) ?: theme;
    [gThemeCache setObject:recolored forKey:theme];
    return recolored;
}

// Paint the chat screen directly: a background view under the message list (covering Instagram's
// own theme background), and the accent as the screen's tint. Works whatever the theme model looks like.
static void IGTPaintChat(UIViewController *vc) {
    NSDictionary *colors = IGTChatThemeColors();
    UIView *root = vc.view;
    UIView *paint = [root viewWithTag:kThemeBackgroundTag];
    if (!colors) { [paint removeFromSuperview]; return; }

    // The message list is the largest scroll view on the screen.
    UIScrollView *list = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    while (queue.count) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([v isKindOfClass:UICollectionView.class] || [v isKindOfClass:UITableView.class]) {
            if (!list || v.bounds.size.width * v.bounds.size.height > list.bounds.size.width * list.bounds.size.height)
                list = (UIScrollView *)v;
            continue;
        }
        [queue addObjectsFromArray:v.subviews];
    }
    if (!list.superview) return;

    if (!paint) {
        paint = [UIView new];
        paint.tag = kThemeBackgroundTag;
        paint.userInteractionEnabled = NO;
    }
    [list.superview insertSubview:paint belowSubview:list]; // (re)inserting keeps it directly under the list
    paint.frame = list.superview.bounds;
    paint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    paint.backgroundColor = colors[@"background"];
    // The pattern is a tiled layer over the color (its marks are see-through), only when one was downloaded.
    UIView *tiles = paint.subviews.firstObject;
    if (!tiles) {
        tiles = [[UIView alloc] initWithFrame:paint.bounds];
        tiles.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [paint addSubview:tiles];
    }
    UIImage *pattern = colors[@"pattern"];
    tiles.backgroundColor = pattern ? [UIColor colorWithPatternImage:pattern] : nil;
    list.backgroundColor = UIColor.clearColor;
    if ([list respondsToSelector:@selector(backgroundView)]) [(UICollectionView *)list backgroundView].hidden = YES;
    root.tintColor = colors[@"accent"];
}

%group ChatPaint
%hook IGDirectThreadViewController
- (void)viewDidLayoutSubviews {
    %orig;
    IGTPaintChat(self);
}
%end
%end

%group ChatThemes
%hook IGDirectThreadThemeProvider
- (id)themeForThreadAppearance:(NSInteger)appearance metadata:(id)metadata isPresentedModally:(BOOL)modal
                isMetaAIThread:(BOOL)metaAI threadMetadata:(id)threadMetadata {
    return IGTThemed(%orig);
}
- (id)themeForThreadMessageAppearance:(NSInteger)appearance metadata:(id)metadata {
    return IGTThemed(%orig);
}
%end
%end

%ctor {
    if (IGTIsExtension()) return;
    if (IGTCanHook(objc_getClass("IGDirectThreadViewController"), @selector(viewDidLayoutSubviews), @"chat theme paint"))
        %init(ChatPaint);
    Class provider = objc_getClass("IGDirectThreadThemeProvider");
    if (IGTCanHook(provider, @selector(themeForThreadAppearance:metadata:isPresentedModally:isMetaAIThread:threadMetadata:), @"chat themes")
        && IGTCanHook(provider, @selector(themeForThreadMessageAppearance:metadata:), @"chat themes")) {
        gThemeCache = [NSMapTable weakToStrongObjectsMapTable];
        [NSNotificationCenter.defaultCenter addObserverForName:IGTSettingsChangedNotification object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *n) { [gThemeCache removeAllObjects]; }];
        %init(ChatThemes);
    }
}
