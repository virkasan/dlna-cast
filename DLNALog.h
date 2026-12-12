//
//  DLNALog.h
//  File-backed logging so the tweak is diagnosable without a syslog tunnel.
//  Log file: <App sandbox>/Documents/DLNACast.log  (view with Filza)
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Append a line to both NSLog and the on-device log file.
void DLNALog(NSString *fmt, ...);

/// Truncate the log file (called once at tweak load).
void DLNALogReset(void);

/// Absolute path of the log file.
NSString *DLNALogPath(void);

NS_ASSUME_NONNULL_END
