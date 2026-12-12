//
//  DLNAManager.m
//  SSDP discovery + UPnP AVTransport / RenderingControl SOAP control
//

#import "DLNAManager.h"
#import "DLNAHTTPRelay.h"
#import "DLNAHTTPClient.h"
#import <arpa/inet.h>
#import <netinet/in.h>
#import <sys/socket.h>
#import <unistd.h>

static NSString *const kAVTransportService = @"urn:schemas-upnp-org:service:AVTransport:1";
static NSString *const kRenderingService   = @"urn:schemas-upnp-org:service:RenderingControl:1";

@interface DLNAManager ()
@property (nonatomic, strong) NSURLSession *session;
@end

@implementation DLNAManager

+ (instancetype)shared {
    static DLNAManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [DLNAManager new];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 6.0;
        cfg.timeoutIntervalForResource = 10.0;
        _session = [NSURLSession sessionWithConfiguration:cfg];
    }
    return self;
}

#pragma mark - XML escaping

static NSString *DLNAEscapeXML(NSString *s) {
    if (!s) return @"";
    NSMutableString *out = [s mutableCopy];
    [out replaceOccurrencesOfString:@"&"  withString:@"&amp;"  options:0 range:NSMakeRange(0, out.length)];
    [out replaceOccurrencesOfString:@"<"  withString:@"&lt;"   options:0 range:NSMakeRange(0, out.length)];
    [out replaceOccurrencesOfString:@">"  withString:@"&gt;"   options:0 range:NSMakeRange(0, out.length)];
    [out replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, out.length)];
    [out replaceOccurrencesOfString:@"'"  withString:@"&apos;" options:0 range:NSMakeRange(0, out.length)];
    return out;
}

#pragma mark - SSDP

- (NSArray<NSURL *> *)ssdpSearchLocations {
    NSMutableArray<NSURL *> *locations = [NSMutableArray array];

    int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (fd < 0) return locations;

    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct timeval tv = { .tv_sec = 1, .tv_usec = 0 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

    struct sockaddr_in dest;
    memset(&dest, 0, sizeof(dest));
    dest.sin_family = AF_INET;
    dest.sin_addr.s_addr = inet_addr("239.255.255.250");
    dest.sin_port = htons(1900);

    const char *msearch =
        "M-SEARCH * HTTP/1.1\r\n"
        "HOST: 239.255.255.250:1900\r\n"
        "MAN: \"ssdp:discover\"\r\n"
        "MX: 2\r\n"
        "ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n"
        "USER-AGENT: iOS/15.0 UPnP/1.1 DLNA/1.0\r\n"
        "\r\n";

    for (int i = 0; i < 3; i++) {
        sendto(fd, msearch, strlen(msearch), 0, (struct sockaddr *)&dest, sizeof(dest));
    }

    char buf[8192];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:4.0];
    while ([deadline timeIntervalSinceNow] > 0) {
        struct sockaddr_in from;
        socklen_t flen = sizeof(from);
        ssize_t n = recvfrom(fd, buf, sizeof(buf) - 1, 0, (struct sockaddr *)&from, &flen);
        if (n <= 0) continue;
        buf[n] = '\0';
        NSString *resp = [[NSString alloc] initWithBytes:buf length:(NSUInteger)n encoding:NSUTF8StringEncoding];
        if (!resp) continue;

        for (NSString *line in [resp componentsSeparatedByString:@"\r\n"]) {
            NSRange r = [line rangeOfString:@"LOCATION" options:NSCaseInsensitiveSearch];
            if (r.location == NSNotFound) continue;
            NSString *loc = [[line substringFromIndex:NSMaxRange(r)] stringByTrimmingCharactersInSet:
                             [NSCharacterSet characterSetWithCharactersInString:@": \t"]];
            NSURL *u = [NSURL URLWithString:loc];
            if (!u) continue;
            BOOL dup = NO;
            for (NSURL *existing in locations) {
                if ([existing.absoluteString isEqualToString:u.absoluteString]) { dup = YES; break; }
            }
            if (!dup) [locations addObject:u];
            break;
        }
    }
    close(fd);
    return locations;
}

- (void)discoverDevicesWithCompletion:(void (^)(NSArray<DLNADevice *> *))completion {
    if (!completion) return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray<NSURL *> *locations = [self ssdpSearchLocations];
            NSMutableArray<DLNADevice *> *devices = [NSMutableArray array];
            dispatch_group_t group = dispatch_group_create();

            for (NSURL *loc in locations) {
                dispatch_group_enter(group);
                [DLNADevice deviceFromLocation:loc completion:^(DLNADevice *device) {
                    if (device) [devices addObject:device];
                    dispatch_group_leave(group);
                }];
            }

            dispatch_group_notify(group, dispatch_get_main_queue(), ^{
                completion([devices copy]);
            });
        }
    });
}

#pragma mark - SOAP

- (void)soapAction:(NSString *)action
           service:(NSString *)serviceType
        controlURL:(NSString *)controlURL
          bodyXML:(NSString *)bodyXML
        completion:(void (^)(BOOL ok, NSString *message))completion {
    if (!controlURL.length) {
        if (completion) completion(NO, @"设备缺少控制地址");
        return;
    }
    NSString *envelope =
        @"<?xml version=\"1.0\" encoding=\"utf-8\"?>"
        "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
        "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">"
        "<s:Body>"
        "<u:%@ xmlns:u=\"%@\">%@</u:%@>"
        "</s:Body></s:Envelope>";
    NSString *body = [NSString stringWithFormat:envelope, action, serviceType, bodyXML ?: @"", action];

    NSDictionary *headers = @{
        @"Content-Type": @"text/xml; charset=\"utf-8\"",
        @"SOAPACTION": [NSString stringWithFormat:@"\"%@#%@\"", serviceType, action],
        @"Accept": @"*/*"
    };

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *error = nil;
        [DLNAHTTPClient requestURL:[NSURL URLWithString:controlURL]
                            method:@"POST"
                           headers:headers
                              body:[body dataUsingEncoding:NSUTF8StringEncoding]
                           timeout:6.0
                             error:&error];
        BOOL ok = (error == nil);
        NSString *msg = ok ? [NSString stringWithFormat:@"SOAP %@ 成功", action]
                           : (error.localizedDescription ?: @"网络错误");
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, msg); });
    });
}

#pragma mark - Public casting API

- (void)castURL:(NSURL *)mediaURL
       toDevice:(DLNADevice *)device
     completion:(void (^)(BOOL, NSString *))completion {
    if (!mediaURL || !device) {
        if (completion) completion(NO, @"没有可投屏的视频地址");
        return;
    }

    // Normalize through local relay so HTTPS sources / custom headers work on DLNA TVs.
    NSURL *playableURL = [[DLNAHTTPRelay shared] relayURLForURL:mediaURL];

    NSString *escaped = DLNAEscapeXML(playableURL.absoluteString);
    NSString *title = DLNAEscapeXML(mediaURL.lastPathComponent ?: @"大师兄影视");
    NSString *meta = [NSString stringWithFormat:
        @"<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" "
        "xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
        "xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">"
        "<item id=\"0\" parentID=\"-1\" restricted=\"1\">"
        "<dc:title>%@</dc:title><upnp:class>object.item.videoItem</upnp:class>"
        "<res protocolInfo=\"http-get:*:video/mp4:*\">%@</res>"
        "</item></DIDL-Lite>", title, escaped];
    NSString *metaEscaped = DLNAEscapeXML(meta);

    NSString *setURI = [NSString stringWithFormat:
        @"<InstanceID>0</InstanceID>"
        "<CurrentURI>%@</CurrentURI>"
        "<CurrentURIMetaData>%@</CurrentURIMetaData>", escaped, metaEscaped];

    [self soapAction:@"SetAVTransportURI"
             service:kAVTransportService
          controlURL:device.avTransportControlURL
            bodyXML:setURI
          completion:^(BOOL ok, NSString *message) {
              if (!ok) { if (completion) completion(NO, message); return; }
              NSString *play = @"<InstanceID>0</InstanceID><Speed>1</Speed>";
              [self soapAction:@"Play"
                       service:kAVTransportService
                    controlURL:device.avTransportControlURL
                      bodyXML:play
                    completion:completion];
          }];
}

- (void)pauseDevice:(DLNADevice *)device completion:(void (^)(BOOL))completion {
    [self soapAction:@"Pause" service:kAVTransportService controlURL:device.avTransportControlURL
            bodyXML:@"<InstanceID>0</InstanceID>"
          completion:^(BOOL ok, NSString *m) { if (completion) completion(ok); }];
}

- (void)resumeDevice:(DLNADevice *)device completion:(void (^)(BOOL))completion {
    [self soapAction:@"Play" service:kAVTransportService controlURL:device.avTransportControlURL
            bodyXML:@"<InstanceID>0</InstanceID><Speed>1</Speed>"
          completion:^(BOOL ok, NSString *m) { if (completion) completion(ok); }];
}

- (void)stopDevice:(DLNADevice *)device completion:(void (^)(BOOL))completion {
    [self soapAction:@"Stop" service:kAVTransportService controlURL:device.avTransportControlURL
            bodyXML:@"<InstanceID>0</InstanceID>"
          completion:^(BOOL ok, NSString *m) { if (completion) completion(ok); }];
}

- (void)setVolume:(NSInteger)volume device:(DLNADevice *)device completion:(void (^)(BOOL))completion {
    if (!device.renderingControlURL.length) { if (completion) completion(NO); return; }
    NSString *body = [NSString stringWithFormat:
        @"<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>%ld</DesiredVolume>", (long)volume];
    [self soapAction:@"SetVolume" service:kRenderingService controlURL:device.renderingControlURL
            bodyXML:body completion:^(BOOL ok, NSString *m) { if (completion) completion(ok); }];
}

@end
