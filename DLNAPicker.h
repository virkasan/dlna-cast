//
//  DLNAPicker.h
//  Floating "DLNA" button + renderer picker UI.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface DLNAPicker : NSObject

+ (instancetype)shared;

/// Install a draggable floating DLNA button above the app UI.
- (void)installFloatingButton;

/// Present the renderer picker (called by the floating button).
- (void)show;

@end

NS_ASSUME_NONNULL_END
