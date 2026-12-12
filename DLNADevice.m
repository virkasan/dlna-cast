//
//  DLNADevice.m
//

#import "DLNADevice.h"
#import "DLNAHTTPClient.h"

#pragma mark - Internal XML parser

@interface DLNADeviceParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) DLNADevice *device;
@property (nonatomic, copy)   NSString *currentElement;
@property (nonatomic, copy)   NSString *currentService;
@property (nonatomic, strong) NSMutableString *currentText;
@property (nonatomic, copy)   NSString *avControlRelative;
@property (nonatomic, copy)   NSString *rcControlRelative;
@property (nonatomic, copy)   NSString *urlBaseRaw;
@end

@implementation DLNADeviceParser

- (instancetype)init {
    self = [super init];
    if (self) {
        _device = [DLNADevice new];
        _currentText = [NSMutableString string];
    }
    return self;
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName
    attributes:(NSDictionary<NSString *, NSString *> *)attributeDict {
    self.currentElement = elementName;
    [self.currentText setString:@""];
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    [self.currentText appendString:string];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName {
    NSString *value = [self.currentText stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (value.length == 0) { self.currentElement = nil; return; }

    if ([elementName isEqualToString:@"friendlyName"]) {
        self.device.name = value;
    } else if ([elementName isEqualToString:@"UDN"]) {
        self.device.uuid = value;
    } else if ([elementName isEqualToString:@"URLBase"]) {
        self.urlBaseRaw = value;
    } else if ([elementName isEqualToString:@"serviceType"]) {
        // Remember which service the following controlURL belongs to.
        if ([value containsString:@"AVTransport"]) self.currentService = @"av";
        else if ([value containsString:@"RenderingControl"]) self.currentService = @"rc";
        else self.currentService = nil;
    } else if ([elementName isEqualToString:@"controlURL"]) {
        if ([self.currentService isEqualToString:@"av"]) {
            self.avControlRelative = value;
        } else if ([self.currentService isEqualToString:@"rc"]) {
            self.rcControlRelative = value;
        }
    }
    self.currentElement = nil;
}

@end

#pragma mark - DLNADevice

@implementation DLNADevice

- (NSString *)description {
    return [NSString stringWithFormat:@"<DLNADevice %@ uuid=%@ av=%@ rc=%@>",
            self.name, self.uuid, self.avTransportControlURL, self.renderingControlURL];
}

+ (void)deviceFromLocation:(NSURL *)location
                completion:(void (^)(DLNADevice * _Nullable device))completion {
    if (!completion) return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        NSData *data = [DLNAHTTPClient requestURL:location method:@"GET" headers:nil body:nil timeout:4.0 error:&err];
        if (err || !data) { dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); }); return; }

            DLNADeviceParser *parser = [DLNADeviceParser new];
            NSXMLParser *xml = [[NSXMLParser alloc] initWithData:data];
            xml.delegate = parser;
            [xml parse];

            DLNADevice *device = parser.device;
            device.location = location;

            // Determine URLBase: explicit <URLBase> else origin of LOCATION
            NSURL *base = nil;
            if (parser.urlBaseRaw.length) {
                base = [NSURL URLWithString:parser.urlBaseRaw];
            }
            if (!base) {
                NSURLComponents *c = [NSURLComponents componentsWithURL:location resolvingAgainstBaseURL:NO];
                c.path = @"/"; c.query = nil; c.fragment = nil;
                base = c.URL;
            }
            device.baseURL = base;

            // Resolve absolute control URLs
            if (parser.avControlRelative.length) {
                device.avTransportControlURL = [NSURL URLWithString:parser.avControlRelative
                                                      relativeToURL:base].absoluteString;
            }
            if (parser.rcControlRelative.length) {
                device.renderingControlURL = [NSURL URLWithString:parser.rcControlRelative
                                                     relativeToURL:base].absoluteString;
                device.supportsSetVolume = YES;
            }

            BOOL valid = device.name.length > 0 && device.avTransportControlURL.length > 0;
            dispatch_async(dispatch_get_main_queue(), ^{ completion(valid ? device : nil); });
    });
}

@end
