//
//  Tweak.m
//  DLNA cast for 大师兄影视 (com.dsxys.app) 9.0.1
//
//  Pure Objective-C runtime swizzling — NO CydiaSubstrate / ElleKit symbols.
//  Works both as a jailbreak deb (ElleKit injection) and as a statically
//  injected dylib via TrollFools / insert_dylib into a TrollStore app.
//
//  Captures the current AVPlayer media URL and installs a draggable "DLNA"
//  floating button. Original AirPlay (AVRoutePickerView) is untouched.
//

#import <objc/runtime.h>
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import "DLNAManager.h"
#import "DLNAPicker.h"
#import "DLNAHTTPRelay.h"

#pragma mark - helpers

static void DLNACaptureURL(NSURL *url) {
    if (!url) return;
    NSString *scheme = url.scheme.lowercaseString;
    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) return;
    [DLNAManager shared].currentMediaURL = url;
    NSLog(@"[DLNA] captured URL: %@", url.absoluteString);
}

static NSURL *DLNAURLFromItem(AVPlayerItem *item) {
    if (!item) return nil;
    AVAsset *asset = item.asset;
    if ([asset isKindOfClass:[AVURLAsset class]]) return ((AVURLAsset *)asset).URL;
    return nil;
}

static void DLNASwizzle(Class cls, BOOL classMethod, SEL original, SEL replacement) {
    Method a = classMethod ? class_getClassMethod(cls, original) : class_getInstanceMethod(cls, original);
    Method b = classMethod ? class_getClassMethod(cls, replacement) : class_getInstanceMethod(cls, replacement);
    if (!a || !b) {
        NSLog(@"[DLNA] swizzle skip %@ %@ (method missing)", cls, NSStringFromSelector(original));
        return;
    }
    method_exchangeImplementations(a, b);
    NSLog(@"[DLNA] swizzled %@ %@", cls, NSStringFromSelector(original));
}

#pragma mark - AVPlayer hooks

@interface AVPlayer (DLNAHook)
+ (instancetype)dlna_playerWithURL:(NSURL *)url;
+ (instancetype)dlna_playerWithPlayerItem:(AVPlayerItem *)item;
- (void)dlna_replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item;
@end

@implementation AVPlayer (DLNAHook)

+ (instancetype)dlna_playerWithURL:(NSURL *)url {
    DLNACaptureURL(url);
    return [self dlna_playerWithURL:url]; // calls original after exchange
}

+ (instancetype)dlna_playerWithPlayerItem:(AVPlayerItem *)item {
    DLNACaptureURL(DLNAURLFromItem(item));
    return [self dlna_playerWithPlayerItem:item];
}

- (void)dlna_replaceCurrentItemWithPlayerItem:(AVPlayerItem *)item {
    DLNACaptureURL(DLNAURLFromItem(item));
    [self dlna_replaceCurrentItemWithPlayerItem:item];
}

@end

#pragma mark - AVPlayerItem hooks

@interface AVPlayerItem (DLNAHook)
+ (instancetype)dlna_playerItemWithURL:(NSURL *)url;
- (instancetype)dlna_initWithURL:(NSURL *)url;
- (instancetype)dlna_initWithAsset:(AVAsset *)asset;
@end

@implementation AVPlayerItem (DLNAHook)

+ (instancetype)dlna_playerItemWithURL:(NSURL *)url {
    DLNACaptureURL(url);
    return [self dlna_playerItemWithURL:url];
}

- (instancetype)dlna_initWithURL:(NSURL *)url {
    DLNACaptureURL(url);
    return [self dlna_initWithURL:url];
}

- (instancetype)dlna_initWithAsset:(AVAsset *)asset {
    if ([asset isKindOfClass:[AVURLAsset class]]) DLNACaptureURL(((AVURLAsset *)asset).URL);
    return [self dlna_initWithAsset:asset];
}

@end

#pragma mark - entry point (no Substrate needed)

__attribute__((constructor)) static void DLNAInit(void) {
    @autoreleasepool {
        NSLog(@"[DLNA] DLNACast loaded into process");

        DLNASwizzle([AVPlayer class], YES,
                    @selector(playerWithURL:), @selector(dlna_playerWithURL:));
        DLNASwizzle([AVPlayer class], YES,
                    @selector(playerWithPlayerItem:), @selector(dlna_playerWithPlayerItem:));
        DLNASwizzle([AVPlayer class], NO,
                    @selector(replaceCurrentItemWithPlayerItem:), @selector(dlna_replaceCurrentItemWithPlayerItem:));
        DLNASwizzle([AVPlayerItem class], YES,
                    @selector(playerItemWithURL:), @selector(dlna_playerItemWithURL:));
        DLNASwizzle([AVPlayerItem class], NO,
                    @selector(initWithURL:), @selector(dlna_initWithURL:));
        DLNASwizzle([AVPlayerItem class], NO,
                    @selector(initWithAsset:), @selector(dlna_initWithAsset:));

        // Start the local relay listener.
        (void)[DLNAHTTPRelay shared];

        // Install the floating button after launch.
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    [[DLNAPicker shared] installFloatingButton];
                });
            }];
    }
}
