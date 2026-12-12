//
//  DLNAHTTPClient.h
//  Raw BSD-socket HTTP/1.1 client — bypasses ATS/Info.plist restrictions.
//  Used for UPnP device description + SOAP control on the local network.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DLNAHTTPClient : NSObject

+ (NSData *)requestURL:(NSURL *)url
                method:(NSString *)method
               headers:(nullable NSDictionary<NSString *, NSString *> *)headers
                  body:(nullable NSData *)body
               timeout:(NSTimeInterval)timeout
                 error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
