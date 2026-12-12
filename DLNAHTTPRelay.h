//
//  DLNAHTTPRelay.h
//  Local HTTP relay: lets DLNA TVs play HTTPS / custom-header media from the app.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DLNAHTTPRelay : NSObject

+ (instancetype)shared;

/// Returns http://127.0.0.1:<port>/media?src=<encoded-url> for the given origin URL.
- (NSURL *)relayURLForURL:(NSURL *)originURL;

@end

NS_ASSUME_NONNULL_END
