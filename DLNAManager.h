//
//  DLNAManager.h
//  DLNA tweak for 大师兄影视
//

#import <Foundation/Foundation.h>
#import "DLNADevice.h"

NS_ASSUME_NONNULL_BEGIN

@interface DLNAManager : NSObject

+ (instancetype)shared;

/// The most recently observed AVPlayer media URL (captured by the tweak hook).
@property (nonatomic, strong, nullable) NSURL *currentMediaURL;

/// Discover MediaRenderers on the LAN. completion is called on the main queue.
- (void)discoverDevicesWithCompletion:(void (^)(NSArray<DLNADevice *> *devices))completion;

/// Push a media URL to a renderer (SetAVTransportURI + Play).
- (void)castURL:(NSURL *)mediaURL
       toDevice:(DLNADevice *)device
     completion:(void (^)(BOOL success, NSString *message))completion;

/// Transport control.
- (void)pauseDevice:(DLNADevice *)device completion:(void (^)(BOOL ok))completion;
- (void)resumeDevice:(DLNADevice *)device completion:(void (^)(BOOL ok))completion;
- (void)stopDevice:(DLNADevice *)device completion:(void (^)(BOOL ok))completion;
- (void)setVolume:(NSInteger)volume device:(DLNADevice *)device completion:(void (^)(BOOL ok))completion;

@end

NS_ASSUME_NONNULL_END
