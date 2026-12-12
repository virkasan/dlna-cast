//
//  DLNAPicker.m
//

#import "DLNAPicker.h"
#import "DLNAManager.h"

@interface DLNAPicker ()
@property (nonatomic, strong) UIWindow *overlayWindow;
@property (nonatomic, strong) UIButton *floatingButton;
@property (nonatomic, strong) NSArray<DLNADevice *> *devices;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation DLNAPicker

+ (instancetype)shared {
    static DLNAPicker *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [DLNAPicker new]; });
    return instance;
}

#pragma mark - floating button

- (void)installFloatingButton {
    if (self.overlayWindow) return;

    UIWindow *overlay = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    overlay.windowLevel = UIWindowLevelAlert + 2;
    overlay.backgroundColor = [UIColor clearColor];
    overlay.hidden = NO;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    CGFloat size = 56;
    button.frame = CGRectMake(CGRectGetWidth(overlay.bounds) - size - 12,
                              CGRectGetHeight(overlay.bounds) * 0.58,
                              size, size);
    button.layer.cornerRadius = size / 2;
    button.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.62];
    button.layer.borderColor = [UIColor colorWithRed:0.20 green:0.78 blue:0.98 alpha:0.95].CGColor;
    button.layer.borderWidth = 1.5;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [button setTitle:@"DLNA" forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.alpha = 0.85;
    [button addTarget:self action:@selector(buttonTapped) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(buttonPanned:)];
    [button addGestureRecognizer:pan];

    [overlay addSubview:button];
    self.overlayWindow = overlay;
    self.floatingButton = button;
}

- (void)buttonPanned:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    CGPoint delta = [pan translationInView:v.superview];
    v.center = CGPointMake(v.center.x + delta.x, v.center.y + delta.y);
    [pan setTranslation:CGPointZero inView:v.superview];
}

- (void)buttonTapped {
    [self show];
}

#pragma mark - picker

- (UIViewController *)topViewController {
    UIViewController *vc = self.overlayWindow.rootViewController;
    if (!vc) {
        vc = [UIApplication sharedApplication].keyWindow.rootViewController;
    }
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)show {
    UIViewController *host = [self topViewController];
    if (!host) return;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"投屏到设备"
                                                                  message:@"正在搜索 DLNA/UPnP 设备…"
                                                           preferredStyle:UIAlertControllerStyleActionSheet];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.frame = CGRectMake(12, 36, 20, 20);
    [self.spinner startAnimating];
    [sheet.view addSubview:self.spinner];

    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:sheet animated:YES completion:nil];

    __weak typeof(sheet) weakSheet = sheet;
    [[DLNAManager shared] discoverDevicesWithCompletion:^(NSArray<DLNADevice *> *devices) {
        self.devices = devices;
        [sheet setMessage:devices.count ? [NSString stringWithFormat:@"找到 %lu 台设备", (unsigned long)devices.count]
                                        : @"未找到 DLNA 设备（请确认电视开启且同一 Wi‑Fi）"];
        [self.spinner stopAnimating];
        [self.spinner removeFromSuperview];

        for (DLNADevice *device in devices) {
            [sheet addAction:[UIAlertAction actionWithTitle:device.name ?: @"未知设备"
                                                     style:UIAlertActionStyleDefault
                                                   handler:^(UIAlertAction *a) {
                [self castToDevice:device];
            }]];
        }

        // Re-present so the added actions and message are visible on iOS.
        if (weakSheet.isBeingPresented == NO && weakSheet.presentingViewController) {
            [weakSheet dismissViewControllerAnimated:NO completion:^{
                [host presentViewController:weakSheet animated:NO completion:nil];
            }];
        }
    }];
}

- (void)castToDevice:(DLNADevice *)device {
    NSURL *url = [DLNAManager shared].currentMediaURL;
    if (!url) {
        [self alertWithTitle:@"无法投屏" message:@"未捕获到当前播放地址，请先播放视频再投屏"];
        return;
    }
    [self alertWithTitle:@"正在投屏" message:[NSString stringWithFormat:@"%@\n%@", device.name, url.absoluteString]];

    [[DLNAManager shared] castURL:url toDevice:device completion:^(BOOL success, NSString *message) {
        [self alertWithTitle:success ? @"投屏成功" : @"投屏失败" message:message];
    }];
}

- (void)alertWithTitle:(NSString *)title message:(NSString *)message {
    UIViewController *host = [self topViewController];
    if (!host) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                  message:message
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

@end
