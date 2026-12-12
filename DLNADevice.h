//
//  DLNADevice.h
//  DLNA tweak for 大师兄影视
//
//  UPnP/DLNA MediaRenderer model parsed from a device description XML.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DLNADevice : NSObject

@property (nonatomic, copy)   NSString *name;          // friendlyName
@property (nonatomic, copy)   NSString *uuid;          // UDN
@property (nonatomic, strong) NSURL    *baseURL;        // URLBase (or derived from LOCATION)
@property (nonatomic, strong) NSURL    *location;       // description document URL
@property (nonatomic, copy)   NSString *avTransportControlURL;   // absolute URL string
@property (nonatomic, copy)   NSString *renderingControlURL;     // absolute URL string
@property (nonatomic, assign) BOOL      supportsSetVolume;

/// Asynchronously fetch `location`, parse the description XML, and call completion on the main queue.
+ (void)deviceFromLocation:(NSURL *)location
                completion:(void (^)(DLNADevice * _Nullable device))completion;

@end

NS_ASSUME_NONNULL_END
