// Simulator-only vendor HID transport for the hinge and orientation controls.
// Protocol references: https://github.com/appium/appium-ios/pull/81
// and https://github.com/appium/appium-ios/pull/156.
// Never bundle this helper or its private entitlements into the app.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach/mach_time.h>

typedef CFDataRef (*EncodePayload)(CFTypeRef, CFOptionFlags);
typedef CFTypeRef (*NewVendorEvent)(CFAllocatorRef, uint64_t, uint32_t,
                                    uint32_t, uint32_t, uint8_t *, CFIndex, uint32_t);
typedef CFTypeRef (*NewClient)(CFAllocatorRef);
typedef void (*SendEvent)(CFTypeRef, CFTypeRef);

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) {
            fprintf(stderr, "usage: duo-pose hinge 0|180 OR duo-pose orientation portrait|landscape-left|landscape-right|pud\n");
            return 2;
        }
        NSString *operation = @(argv[1]), *argument = @(argv[2]);
        NSString *source = nil, *kind = nil;
        id value = nil;
        if ([operation isEqualToString:@"hinge"] &&
            [@[@"0", @"180"] containsObject:argument]) {
            source = @"hinge-slider-control";
            kind = @"range";
            value = @(argument.doubleValue);
        } else if ([operation isEqualToString:@"orientation"] &&
                   [@[@"portrait", @"landscape-left", @"landscape-right", @"pud"] containsObject:argument]) {
            source = @"orientation-picker-control";
            kind = @"enum";
            value = argument;
        } else {
            fprintf(stderr, "Unsupported pose request\n");
            return 2;
        }

        void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (!iokit) {
            fprintf(stderr, "Cannot load simulator IOKit\n");
            return 1;
        }
        EncodePayload encode = (EncodePayload)dlsym(iokit, "IOCFSerialize");
        NewVendorEvent newEvent = (NewVendorEvent)dlsym(iokit, "IOHIDEventCreateVendorDefinedEvent");
        NewClient newClient = (NewClient)dlsym(iokit, "IOHIDEventSystemClientCreate");
        SendEvent send = (SendEvent)dlsym(iokit, "IOHIDEventSystemClientDispatchEvent");
        if (!encode || !newEvent || !newClient || !send) {
            fprintf(stderr, "Simulator HID APIs unavailable\n");
            return 1;
        }
        NSDictionary *message = @{
            @"provider": @"com.apple.Virtualization.VirtualMachines",
            @"source": source, @"type": kind, @"value": value
        };
        CFDataRef bytes = encode((__bridge CFTypeRef)message, 1);
        if (!bytes) {
            fprintf(stderr, "Cannot encode simulator HID payload\n");
            return 1;
        }
        CFTypeRef event = newEvent(kCFAllocatorDefault, mach_absolute_time(),
            0xff61, 0x5b, 0, (uint8_t *)CFDataGetBytePtr(bytes), CFDataGetLength(bytes), 0);
        CFRelease(bytes);
        CFTypeRef client = newClient(kCFAllocatorDefault);
        if (event && client) {
            send(client, event);
            [NSThread sleepForTimeInterval:0.5];
        }
        BOOL submitted = event && client;
        if (event) CFRelease(event);
        if (client) CFRelease(client);
        fprintf(stderr, "%s %s: %s\n", argv[1], argv[2], submitted ? "submitted" : "failed");
        return submitted ? 0 : 1;
    }
}
