//
//  DLNALog.m
//
//  Self-contained file logger. No third-party deps. Uses C stdio so it works
//  even very early in process launch (dylib constructor) before UIKit is up.
//

#import "DLNALog.h"
#import <stdarg.h>
#import <stdio.h>
#import <time.h>
#import <unistd.h>

static NSString *DLNALogFilePath(void) {
    // Prefer the app's Documents directory (sandbox-writable, visible in Filza).
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *dir = paths.firstObject;
    if (!dir) dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    return [dir stringByAppendingPathComponent:@"DLNACast.log"];
}

NSString *DLNALogPath(void) {
    return DLNALogFilePath();
}

void DLNALogReset(void) {
    const char *path = [DLNALogFilePath() fileSystemRepresentation];
    FILE *f = fopen(path, "w");
    if (f) fclose(f);
}

void DLNALog(NSString *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);

    // Also emit to syslog for people who do have a syslog tunnel.
    NSLog(@"[DLNA] %@", msg);

    const char *path = [DLNALogFilePath() fileSystemRepresentation];
    FILE *f = fopen(path, "a");
    if (!f) return;
    time_t now = time(NULL);
    struct tm lt;
    localtime_r(&now, &lt);
    fprintf(f, "[%02d:%02d:%02d] %s\n",
            lt.tm_hour, lt.tm_min, lt.tm_sec,
            [msg UTF8String] ?: "(null)");
    fclose(f);
}
