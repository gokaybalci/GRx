#import "IGT.h"
#import <objc/message.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h> // declarations only: IGTPlayVideo looks the classes up by name

static const unsigned long long kMaxLogBytes = 512 * 1024;

// Public in macOS Security, exported (but without headers) on iOS.
typedef struct __SecTask *SecTaskRef;
extern "C" SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern "C" CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

id IGTEntitlement(NSString *key) {
    SecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
    if (!task) return nil;
    id value = CFBridgingRelease(SecTaskCopyValueForEntitlement(task, (__bridge CFStringRef)key, NULL));
    CFRelease(task);
    return value;
}

BOOL IGTIsExtension(void) { return [NSBundle.mainBundle.bundlePath hasSuffix:@".appex"]; }

NSString *IGTSharedAppGroup(void) {
    static NSString *group;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id groups = IGTEntitlement(@"com.apple.security.application-groups");
        group = [groups isKindOfClass:NSArray.class] ? [groups firstObject] : nil;
    });
    return group;
}

NSURL *IGTLogFileURL(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = IGTSharedAppGroup() ? [fm containerURLForSecurityApplicationGroupIdentifier:IGTSharedAppGroup()] : nil;
    dir = dir ?: [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [dir URLByAppendingPathComponent:@"GRx.log"];
}

void IGTLogLine(NSString *line) {
    if (IGTIsExtension()) line = [@"[notification extension] " stringByAppendingString:line];
    NSLog(@"[GRx] %@", line);
    static dispatch_queue_t queue;
    static NSDateFormatter *stamp;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("grx.log", DISPATCH_QUEUE_SERIAL);
        stamp = [NSDateFormatter new];
        stamp.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    NSDate *now = NSDate.date;
    dispatch_async(queue, ^{
        NSURL *url = IGTLogFileURL();
        NSString *path = url.path;
        NSFileManager *fm = NSFileManager.defaultManager;
        // Start over when the file gets big, so it never grows without bound.
        if ([[fm attributesOfItemAtPath:path error:nil] fileSize] > kMaxLogBytes) [fm removeItemAtPath:path error:nil];
        if (![fm fileExistsAtPath:path]) [fm createFileAtPath:path contents:nil attributes:nil];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingToURL:url error:nil];
        [h seekToEndOfFile];
        [h writeData:[[NSString stringWithFormat:@"%@ %@\n", [stamp stringFromDate:now], line] dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    });
}

@implementation IGTBlockTarget
- (void)fire:(id)sender { self.block(sender); }
@end

// Only hook methods the class implements itself: hooking an inherited
// UIKit method would change every screen in the app.
int gIGTHooksOn, gIGTHooksSkipped;

BOOL IGTCanHook(Class cls, SEL sel, NSString *what) {
    BOOL found = NO;
    unsigned int n = 0;
    Method *methods = cls ? class_copyMethodList(cls, &n) : NULL;
    for (unsigned int i = 0; i < n && !found; i++) found = method_getName(methods[i]) == sel;
    free(methods);
    if (found) gIGTHooksOn++;
    else {
        gIGTHooksSkipped++;
        IGTLog(@"skipping %@ hook: not in this Instagram version", what);
    }
    return found;
}

UIWindow *IGTKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) if (w.isKeyWindow) return w;
    }
    return nil;
}

UIViewController *IGTTopViewController(void) {
    UIViewController *vc = IGTKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

void IGTConfirm(NSString *title, NSString *action, void (^go)(void)) {
    UIViewController *top = IGTTopViewController();
    if (!top) { go(); return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) { go(); }]];
    [top presentViewController:alert animated:YES completion:nil];
}

void IGTToast(NSString *text) {
    UIWindow *window = IGTKeyWindow();
    if (!window) return;
    UILabel *label = [UILabel new];
    label.text = text;
    label.textColor = UIColor.whiteColor;
    label.backgroundColor = [UIColor colorWithWhite:0 alpha:0.8];
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    label.layer.cornerRadius = 10;
    label.clipsToBounds = YES;
    CGSize size = [label sizeThatFits:CGSizeMake(window.bounds.size.width - 64, 40)];
    label.frame = CGRectMake(0, 0, size.width + 32, size.height + 20);
    label.center = CGPointMake(CGRectGetMidX(window.bounds), window.safeAreaInsets.top + 40);
    [window addSubview:label];
    [UIView animateWithDuration:0.3 delay:2 options:0 animations:^{ label.alpha = 0; }
                     completion:^(BOOL done) { [label removeFromSuperview]; }];
}

UIColor *IGTColorFromHex(NSString *hex) {
    NSString *s = [hex stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# "]];
    unsigned int rgb = 0;
    if (s.length != 6 || ![[NSScanner scannerWithString:s] scanHexInt:&rgb]) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0 alpha:1];
}

NSString *IGTHexFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return nil;
    auto byte = [](CGFloat v) { return (int)lround(MIN(MAX(v, 0), 1) * 255); };
    return [NSString stringWithFormat:@"#%02X%02X%02X", byte(r), byte(g), byte(b)];
}

id IGTIvar(id obj, const char *name) {
    Ivar iv = obj ? class_getInstanceVariable(object_getClass(obj), name) : NULL;
    const char *type = iv ? ivar_getTypeEncoding(iv) : NULL;
    return (type && type[0] == '@') ? object_getIvar(obj, iv) : nil;
}

// Full-screen image viewer: pinch to zoom, tap to close, save to Photos.
@interface IGTImageViewer : UIViewController <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong) UIImageView *imageView;
@end

@implementation IGTImageViewer
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scroll.delegate = self;
    scroll.maximumZoomScale = 5;
    self.imageView = [[UIImageView alloc] initWithFrame:scroll.bounds];
    self.imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.imageView.contentMode = UIViewContentModeScaleAspectFit;
    self.imageView.image = self.image;
    [scroll addSubview:self.imageView];
    [self.view addSubview:scroll];
    [scroll addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];

    __weak IGTImageViewer *weakSelf = self;
    UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
        UIImage *img = weakSelf.image;
        if (img) UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil);
        IGTToast(@"Saved to Photos");
    }]];
    [save setImage:[UIImage systemImageNamed:@"square.and.arrow.down"] forState:UIControlStateNormal];
    save.tintColor = UIColor.whiteColor;
    save.accessibilityLabel = @"Save";
    save.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:save];
    [save.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16].active = YES;
    [save.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16].active = YES;
    [save.widthAnchor constraintEqualToConstant:44].active = YES;
    [save.heightAnchor constraintEqualToConstant:44].active = YES;
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)s { return self.imageView; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

void IGTShowImage(UIImage *image) {
    UIViewController *top = IGTTopViewController();
    if (!image || !top) return;
    IGTImageViewer *viewer = [IGTImageViewer new];
    viewer.image = image;
    viewer.modalPresentationStyle = UIModalPresentationOverFullScreen;
    viewer.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [top presentViewController:viewer animated:YES completion:nil];
}

// Longest text shown inside a view tree (a comment cell's body beats its username and timestamp).
NSString *IGTLongestText(UIView *root) {
    NSString *best = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count; i++) {
        UIView *v = queue[i];
        NSString *text = nil;
        if ([v respondsToSelector:@selector(attributedText)]) text = [[(id)v attributedText] string];
        if (!text.length && [v respondsToSelector:@selector(text)]) {
            id t = [(id)v text];
            if ([t isKindOfClass:NSString.class]) text = t;
        }
        if (text.length > best.length) best = text;
        [queue addObjectsFromArray:v.subviews];
    }
    return best;
}

// GRx's mark: a two-tone capsule pill (one half solid) with a shine, drawn as a template image so it
// takes the surrounding tint like Instagram's own like/repost icons.
UIImage *IGTPillImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
        f.scale = 8; // stays sharp when drawn big (the settings header)
        UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(28, 28) format:f];
        image = [[r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            CGContextRef c = ctx.CGContext;
            CGContextTranslateCTM(c, 14, 14);
            CGContextRotateCTM(c, -M_PI_4);
            const CGFloat length = 24, thick = 11, line = 2, cap = length / 2 - thick / 2;
            [UIColor.blackColor set];
            UIBezierPath *half = [UIBezierPath bezierPath]; // left half, filled
            [half moveToPoint:CGPointMake(0, -thick / 2)];
            [half addLineToPoint:CGPointMake(-cap, -thick / 2)];
            [half addArcWithCenter:CGPointMake(-cap, 0) radius:thick / 2 startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:NO];
            [half addLineToPoint:CGPointMake(0, thick / 2)];
            [half closePath];
            [half fill];
            UIBezierPath *capsule = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(-length / 2, -thick / 2, length, thick)
                                                               cornerRadius:thick / 2];
            capsule.lineWidth = line;
            [capsule stroke];
            // Shine: a streak cut out of the solid half, continued as a short stroke on the outline half.
            UIBezierPath *shine = [UIBezierPath bezierPath];
            [shine moveToPoint:CGPointMake(-8.5, -2.3)];
            [shine addLineToPoint:CGPointMake(-4, -2.3)];
            shine.lineWidth = 1.5;
            shine.lineCapStyle = kCGLineCapRound;
            [shine strokeWithBlendMode:kCGBlendModeClear alpha:1];
            UIBezierPath *glint = [UIBezierPath bezierPath];
            [glint moveToPoint:CGPointMake(3.5, -2.3)];
            [glint addLineToPoint:CGPointMake(5, -2.3)];
            glint.lineWidth = 1.5;
            glint.lineCapStyle = kCGLineCapRound;
            [glint stroke];
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });
    return image;
}

UIButton *IGTPillButton(NSString *label, void (^tap)(void)) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom primaryAction:[UIAction actionWithHandler:^(UIAction *a) { tap(); }]];
    [b setImage:IGTPillImage() forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor; // over media; the profile header sets its own text color
    b.accessibilityLabel = label;
    b.layer.shadowOpacity = 0.25; // soft, like Instagram's icons over reels
    b.layer.shadowRadius = 2;
    b.layer.shadowOffset = CGSizeZero;
    b.frame = CGRectMake(0, 0, 36, 36);
    return b;
}

// Image for an app icon name from CFBundleAlternateIcons ("" = the primary icon).
UIImage *IGTAppIconImage(NSString *name) {
    NSDictionary *icons = NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"];
    NSDictionary *entry = name.length ? icons[@"CFBundleAlternateIcons"][name] : icons[@"CFBundlePrimaryIcon"];
    for (NSString *file in [entry[@"CFBundleIconFiles"] reverseObjectEnumerator]) {
        UIImage *img = [UIImage imageNamed:file];
        if (img) return img;
    }
    return name.length ? [UIImage imageNamed:name] : nil;
}

// KVC read that never throws: Instagram's models generate some getters at runtime and drop others.
id IGTSafeValue(id obj, NSString *key) {
    if (!obj) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
}

// Object-returning getter, only when the method really returns an object (nil otherwise, never a crash).
// Centers a pill just above the topmost visible like/comment/repost/share button of a reel UFI,
// so it follows the column when Instagram moves it (e.g. the "Not interested" bar).
void IGTPlacePillAboveUFI(UIView *ufi, UIButton *pill, CGFloat gap) {
    UIView *container = ufi.superview;
    if (!container || !pill) return;
    CGFloat top = CGRectGetMinY(ufi.frame);
    BOOL found = NO;
    for (NSString *name in @[@"likeButton", @"commentButton", @"repostButton", @"sendButton"]) {
        UIView *b = IGTObjGetter(ufi, NSSelectorFromString(name));
        if (![b isKindOfClass:UIView.class] || b.hidden || !b.window) continue;
        CGFloat y = CGRectGetMinY([container convertRect:b.bounds fromView:b]);
        if (!found || y < top) top = y;
        found = YES;
    }
    pill.center = CGPointMake(CGRectGetMidX(ufi.frame), top - pill.bounds.size.height / 2 - gap);
}

id IGTObjGetter(id o, SEL sel) {
    if (![o respondsToSelector:sel] || [o methodSignatureForSelector:sel].methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, sel);
}

static char kSystemPlayerKey, kPlayerClosedKey;

BOOL IGTIsSystemPlayer(id player) {
    return objc_getAssociatedObject(player, &kSystemPlayerKey) != nil;
}

// Runs its block when released. Tied to the player screen, which is released once it's closed
// (or once its picture in picture ends), whichever way it was closed.
@interface IGTOnRelease : NSObject
@property (nonatomic, copy) void (^block)(void);
@end
@implementation IGTOnRelease
- (void)dealloc {
    if (_block) dispatch_async(dispatch_get_main_queue(), _block);
}
@end

// Full-screen system player. AVKit is already loaded by Instagram; looked up by name so GRx doesn't link it.
void IGTPlayVideo(NSURL *url, void (^closed)(void)) {
    AVPlayerViewController *viewer = [NSClassFromString(@"AVPlayerViewController") new];
    if (!viewer || !url) { IGTToast(@"Can't open this video"); if (closed) closed(); return; }
    if (closed) {
        IGTOnRelease *watcher = [IGTOnRelease new];
        watcher.block = closed;
        objc_setAssociatedObject(viewer, &kPlayerClosedKey, watcher, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    AVPlayer *player = [AVPlayer playerWithURL:url];
    objc_setAssociatedObject(player, &kSystemPlayerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    viewer.player = player;
    if (@available(iOS 16.0, *)) { // the player's own speed menu: the system's speeds (up to 2×) plus 4×
        Class speed = NSClassFromString(@"AVPlaybackSpeed");
        NSMutableArray *speeds = [[speed systemDefaultSpeeds] mutableCopy];
        for (NSNumber *rate in @[@2, @4])
            if (![[speeds valueForKey:@"rate"] containsObject:rate])
                [speeds addObject:[[speed alloc] initWithRate:rate.floatValue localizedName:[NSString stringWithFormat:@"%@×", rate]]];
        viewer.speeds = speeds;
    }
    [IGTTopViewController() presentViewController:viewer animated:YES completion:^{ [player play]; }];
}
