//
//  DLNAHTTPClient.m
//  Minimal synchronous HTTP/1.1 over BSD sockets.
//  Bypasses NSURLSession App Transport Security, so no Info.plist edits needed.
//

#import "DLNAHTTPClient.h"
#import <arpa/inet.h>
#import <netdb.h>
#import <netinet/in.h>
#import <sys/socket.h>
#import <unistd.h>
#import <errno.h>

@implementation DLNAHTTPClient

+ (NSData *)requestURL:(NSURL *)url
                method:(NSString *)method
               headers:(NSDictionary<NSString *, NSString *> *)headers
                  body:(NSData *)body
               timeout:(NSTimeInterval)timeout
                 error:(NSError **)error {
    NSString *host = url.host;
    if (!host) {
        if (error) *error = [NSError errorWithDomain:@"DLNAHTTP" code:-1
            userInfo:@{NSLocalizedDescriptionKey: @"no host"}];
        return nil;
    }
    UInt16 port = url.port ? url.port.unsignedShortValue : 80;
    NSString *path = url.path.length ? url.path : @"/";
    if (url.query.length) path = [path stringByAppendingFormat:@"?%@", url.query];

    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    const char *hostCS = host.UTF8String;
    char portStr[8];
    snprintf(portStr, sizeof(portStr), "%u", (unsigned)port);
    int gai = getaddrinfo(hostCS, portStr, &hints, &res);
    if (gai != 0 || !res) {
        if (error) *error = [NSError errorWithDomain:@"DLNAHTTP" code:-2
            userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"DNS fail %d", gai]}];
        return nil;
    }

    int fd = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
    if (fd < 0) { freeaddrinfo(res); return nil; }

    struct timeval tv;
    tv.tv_sec = (long)timeout;
    tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    if (connect(fd, res->ai_addr, res->ai_addrlen) < 0) {
        if (error) *error = [NSError errorWithDomain:@"DLNAHTTP" code:-3
            userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"connect fail errno=%d", errno]}];
        close(fd); freeaddrinfo(res); return nil;
    }
    freeaddrinfo(res);

    NSMutableString *req = [NSMutableString stringWithFormat:@"%@ %@ HTTP/1.1\r\n", method, path];
    [req appendFormat:@"Host: %@:%u\r\n", host, (unsigned)port];
    [req appendString:@"User-Agent: DLNA/1.0 (iOS)\r\n"];
    [req appendString:@"Connection: close\r\n"];
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
        [req appendFormat:@"%@: %@\r\n", k, v];
    }];
    if (body) [req appendFormat:@"Content-Length: %lu\r\n", (unsigned long)body.length];
    [req appendString:@"\r\n"];

    NSMutableData *out = [[req dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    if (body) [out appendData:body];

    const char *p = out.bytes;
    NSUInteger left = out.length;
    while (left > 0) {
        ssize_t w = write(fd, p, left);
        if (w < 0) { if (errno == EINTR) continue; close(fd); return nil; }
        p += w; left -= (NSUInteger)w;
    }

    NSMutableData *response = [NSMutableData data];
    char buf[8192];
    for (;;) {
        ssize_t n = recv(fd, buf, sizeof(buf), 0);
        if (n < 0) { if (errno == EINTR) continue; break; }
        if (n == 0) break;
        [response appendBytes:buf length:(NSUInteger)n];
    }
    close(fd);

    if (!response.length) {
        if (error) *error = [NSError errorWithDomain:@"DLNAHTTP" code:-4
            userInfo:@{NSLocalizedDescriptionKey: @"empty response"}];
        return nil;
    }

    // Split header/body
    NSData *sep = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
    NSRange sepRange = [response rangeOfData:sep options:0 range:NSMakeRange(0, response.length)];
    if (sepRange.location == NSNotFound) {
        if (error) *error = [NSError errorWithDomain:@"DLNAHTTP" code:-5
            userInfo:@{NSLocalizedDescriptionKey: @"malformed response"}];
        return nil;
    }
    NSData *headerData = [response subdataWithRange:NSMakeRange(0, sepRange.location)];
    NSData *bodyData = [response subdataWithRange:NSMakeRange(NSMaxRange(sepRange),
                                                   response.length - NSMaxRange(sepRange))];
    NSString *headerStr = [[NSString alloc] initWithData:headerData encoding:NSUTF8StringEncoding] ?: @"";

    // Handle chunked transfer encoding
    BOOL chunked = NO;
    for (NSString *line in [headerStr componentsSeparatedByString:@"\r\n"]) {
        if ([[line lowercaseString] hasPrefix:@"transfer-encoding:"] &&
            [[line lowercaseString] containsString:@"chunked"]) { chunked = YES; break; }
    }
    if (chunked) {
        NSMutableData *decoded = [NSMutableData data];
        NSUInteger pos = 0;
        while (pos < bodyData.length) {
            NSRange nl = [bodyData rangeOfData:[@"\r\n" dataUsingEncoding:NSASCIIStringEncoding]
                                       options:0 range:NSMakeRange(pos, bodyData.length - pos)];
            if (nl.location == NSNotFound) break;
            NSString *sizeLine = [[NSString alloc] initWithData:[bodyData subdataWithRange:NSMakeRange(pos, nl.location - pos)]
                                                        encoding:NSUTF8StringEncoding] ?: @"";
            NSUInteger chunkSize = 0;
            [[NSScanner scannerWithString:[sizeLine componentsSeparatedByString:@";"][0]] scanHexInt:(unsigned *)&chunkSize];
            pos = NSMaxRange(nl);
            if (chunkSize == 0) break;
            if (pos + chunkSize > bodyData.length) break;
            [decoded appendData:[bodyData subdataWithRange:NSMakeRange(pos, chunkSize)]];
            pos += chunkSize + 2; // skip trailing CRLF
        }
        bodyData = decoded;
    }
    return bodyData;
}

@end
