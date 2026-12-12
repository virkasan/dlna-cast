//
//  DLNAHTTPRelay.m
//  Minimal streaming HTTP proxy (BSD sockets + NSURLSession delegate).
//  Supports Range passthrough, Content-Type / Content-Range / Accept-Ranges.
//

#import "DLNAHTTPRelay.h"
#import <arpa/inet.h>
#import <netinet/in.h>
#import <sys/socket.h>
#import <ifaddrs.h>
#import <unistd.h>

#pragma mark - socket helpers

static ssize_t writen(int fd, const void *buf, size_t n) {
    const char *p = (const char *)buf;
    size_t left = n;
    while (left > 0) {
        ssize_t w = write(fd, p, left);
        if (w < 0) { if (errno == EINTR) continue; return -1; }
        if (w == 0) return (ssize_t)(n - left);
        p += w; left -= (size_t)w;
    }
    return (ssize_t)n;
}

#pragma mark - per-connection proxy

@interface DLNAHTTPRelayConnection : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, assign) int clientFD;
@property (nonatomic, strong) NSURL *origin;
@property (nonatomic, copy)   NSString *rangeHeader;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, assign) BOOL headerSent;
- (instancetype)initWithFD:(int)fd origin:(NSURL *)origin range:(NSString *)range;
- (void)start;
@end

@implementation DLNAHTTPRelayConnection

- (instancetype)initWithFD:(int)fd origin:(NSURL *)origin range:(NSString *)range {
    self = [super init];
    if (self) {
        _clientFD = fd;
        _origin = origin;
        _rangeHeader = range;
    }
    return self;
}

- (void)dealloc {
    if (_clientFD >= 0) close(_clientFD);
}

- (void)start {
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 30;
    self.session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:self.origin];
    [req setValue:@"Mozilla/5.0 (iOS; DLNA Relay)" forHTTPHeaderField:@"User-Agent"];
    if (self.rangeHeader.length) {
        [req setValue:self.rangeHeader forHTTPHeaderField:@"Range"];
    }
    [[self.session dataTaskWithRequest:req] resume];
}

- (void)closeClient {
    if (self.clientFD >= 0) {
        shutdown(self.clientFD, SHUT_WR);
        close(self.clientFD);
        self.clientFD = -1;
    }
    [self.session finishTasksAndInvalidate];
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    NSInteger code = 200;
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        code = ((NSHTTPURLResponse *)response).statusCode;
    }
    NSString *reason = (code == 206) ? @"Partial Content" : @"OK";
    NSMutableString *header = [NSMutableString stringWithFormat:@"HTTP/1.1 %ld %@\r\n", (long)code, reason];

    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        NSDictionary *h = ((NSHTTPURLResponse *)response).allHeaderFields;
        NSString *type = h[@"Content-Type"] ?: h[@"content-type"] ?: @"video/mp4";
        [header appendFormat:@"Content-Type: %@\r\n", type];

        NSString *cr = h[@"Content-Range"] ?: h[@"content-range"];
        if (cr.length) [header appendFormat:@"Content-Range: %@\r\n", cr];

        NSString *ar = h[@"Accept-Ranges"] ?: h[@"accept-ranges"];
        [header appendFormat:@"Accept-Ranges: %@\r\n", ar.length ? ar : @"bytes"];

        NSString *cl = h[@"Content-Length"] ?: h[@"content-length"];
        if (cl.length) [header appendFormat:@"Content-Length: %@\r\n", cl];
    } else {
        [header appendString:@"Content-Type: video/mp4\r\nAccept-Ranges: bytes\r\n"];
    }
    [header appendString:@"Connection: close\r\n\r\n"];

    writen(self.clientFD, header.UTF8String, header.length);
    self.headerSent = YES;
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask
    didReceiveData:(NSData *)data {
    if (self.clientFD >= 0 && data.length) {
        writen(self.clientFD, data.bytes, data.length);
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
didCompleteWithError:(NSError *)error {
    [self closeClient];
}

@end

#pragma mark - Relay server

@interface DLNAHTTPRelay ()
@property (nonatomic, assign) int listenFD;
@property (nonatomic, assign) UInt16 port;
@property (nonatomic, strong) dispatch_source_t acceptSource;
@property (nonatomic, strong) dispatch_queue_t queue;
@end

@implementation DLNAHTTPRelay

+ (instancetype)shared {
    static DLNAHTTPRelay *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [DLNAHTTPRelay new]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _listenFD = -1;
        [self startServer];
    }
    return self;
}

- (void)startServer {
    self.queue = dispatch_queue_create("com.dsxys.dlna.relay", DISPATCH_QUEUE_CONCURRENT);

    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return;
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    // Bind to ALL interfaces so the TV on the LAN can reach the relay.
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons(0);

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) { close(fd); return; }
    if (listen(fd, 32) < 0) { close(fd); return; }

    struct sockaddr_in bound;
    socklen_t blen = sizeof(bound);
    getsockname(fd, (struct sockaddr *)&bound, &blen);
    self.port = ntohs(bound.sin_port);
    self.listenFD = fd;

    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, self.queue);
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(src, ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        int cfd = accept(self.listenFD, NULL, NULL);
        if (cfd >= 0) {
            dispatch_async(self.queue, ^{
                [self handleConnection:cfd];
            });
        }
    });
    dispatch_resume(src);
    self.acceptSource = src;
}

- (void)handleConnection:(int)fd {
    @autoreleasepool {
        NSMutableData *buffer = [NSMutableData data];
        char chunk[4096];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5.0];
        while ([deadline timeIntervalSinceNow] > 0) {
            ssize_t n = recv(fd, chunk, sizeof(chunk), 0);
            if (n <= 0) { close(fd); return; }
            [buffer appendBytes:chunk length:(NSUInteger)n];
            if ([buffer rangeOfData:[@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding]
                            options:0 range:NSMakeRange(0, buffer.length)].location != NSNotFound) break;
        }

        NSString *request = [[NSString alloc] initWithData:buffer encoding:NSUTF8StringEncoding] ?: @"";
        NSString *firstLine = [[request componentsSeparatedByString:@"\r\n"] firstObject] ?: @"";
        NSArray *parts = [firstLine componentsSeparatedByString:@" "];
        if (parts.count < 2 || ![parts[0] isEqualToString:@"GET"]) {
            const char *bad = "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n";
            writen(fd, bad, strlen(bad)); close(fd); return;
        }

        NSURLComponents *reqComponents = [NSURLComponents componentsWithString:parts[1]];
        NSString *srcValue = nil;
        for (NSURLQueryItem *item in reqComponents.queryItems) {
            if ([item.name isEqualToString:@"src"]) { srcValue = item.value; break; }
        }
        NSURL *origin = [NSURL URLWithString:srcValue];
        if (!origin) {
            const char *bad = "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n";
            writen(fd, bad, strlen(bad)); close(fd); return;
        }

        NSString *range = nil;
        for (NSString *line in [request componentsSeparatedByString:@"\r\n"]) {
            if ([[line lowercaseString] hasPrefix:@"range:"]) {
                range = [[line substringFromIndex:6] stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceCharacterSet]];
                break;
            }
        }

        DLNAHTTPRelayConnection *conn = [[DLNAHTTPRelayConnection alloc] initWithFD:fd origin:origin range:range];
        [conn start]; // takes ownership of fd
    }
}

/// Best-effort LAN IP of this device (Wi-Fi interface), fallback to loopback.
static NSString *DLNALANAddress(void) {
    struct ifaddrs *ifaddr = NULL;
    NSString *result = nil;
    if (getifaddrs(&ifaddr) == 0) {
        for (struct ifaddrs *ifa = ifaddr; ifa != NULL; ifa = ifa->ifa_next) {
            if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) continue;
            NSString *name = [NSString stringWithUTF8String:ifa->ifa_name];
            // Wi-Fi on iOS is typically "en0"; skip loopback.
            if ([name isEqualToString:@"lo0"]) continue;
            struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
            char host[INET_ADDRSTRLEN];
            inet_ntop(AF_INET, &sin->sin_addr, host, sizeof(host));
            NSString *ip = [NSString stringWithUTF8String:host];
            if ([ip hasPrefix:@"169.254"]) continue; // link-local
            if ([name isEqualToString:@"en0"]) { result = ip; break; }
            if (!result) result = ip;
        }
        freeifaddrs(ifaddr);
    }
    return result ?: @"127.0.0.1";
}

- (NSURL *)relayURLForURL:(NSURL *)originURL {
    NSURLComponents *c = [NSURLComponents new];
    c.scheme = @"http";
    c.host = DLNALANAddress();
    c.port = @(self.port);
    c.path = @"/media";
    // NSURLQueryItem performs the correct percent-encoding of the value.
    c.queryItems = @[[NSURLQueryItem queryItemWithName:@"src" value:originURL.absoluteString]];
    return c.URL;
}

@end
