// Toggle the iOS Simulator "simulate hardware keyboard" state for a booted device.
// When hardware keyboard simulation is ON, iOS keeps the software keyboard hidden even though
// a native text field is first responder. Turning it OFF makes the real system keyboard
// (with the 123/ABC switch, IME and dictation) appear on screen.
//
// Usage: sim-software-keyboard <udid|all> [off|on] [keyboardType]
// Requires Xcode / CoreSimulator private framework (used only for local Simulator debugging).
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>

static BOOL setHardwareKeyboard(NSString *target, BOOL enabled, unsigned char keyboardType) {
    Class ctxCls = NSClassFromString(@"SimServiceContext");
    if (!ctxCls) {
        fprintf(stderr, "sim-software-keyboard: SimServiceContext not available (is Xcode installed?)\n");
        return NO;
    }
    NSError *err = nil;
    id ctx = ((id(*)(id, SEL, id, NSError **))objc_msgSend)(
        (id)ctxCls,
        NSSelectorFromString(@"sharedServiceContextForDeveloperDir:error:"),
        @"/Applications/Xcode.app/Contents/Developer",
        &err);
    if (!ctx) {
        fprintf(stderr, "sim-software-keyboard: context error: %s\n", [[err description] UTF8String]);
        return NO;
    }
    id set = ((id(*)(id, SEL, NSError **))objc_msgSend)(
        ctx,
        NSSelectorFromString(@"defaultDeviceSetWithError:"),
        &err);
    if (!set) {
        fprintf(stderr, "sim-software-keyboard: device set error: %s\n", [[err description] UTF8String]);
        return NO;
    }
    NSArray *devices = ((id(*)(id, SEL))objc_msgSend)(set, NSSelectorFromString(@"devices"));
    BOOL any = NO;
    for (id d in devices) {
        NSString *udid = nil;
        NSNumber *state = nil;
        @try { udid = [d valueForKey:@"UDID"]; } @catch (NSException *e) {}
        @try { state = [d valueForKey:@"state"]; } @catch (NSException *e) {}
        if ([udid isKindOfClass:[NSUUID class]]) udid = [(NSUUID *)udid UUIDString];
        if (![udid isKindOfClass:[NSString class]]) continue;
        if (![target isEqualToString:@"all"] && ![udid isEqualToString:target]) continue;
        if (!state || [state integerValue] != 3) continue; // 3 = Booted
        NSError *err2 = nil;
        BOOL ok = ((BOOL(*)(id, SEL, BOOL, unsigned char, NSError **))objc_msgSend)(
            d,
            NSSelectorFromString(@"setHardwareKeyboardEnabled:keyboardType:error:"),
            enabled,
            keyboardType,
            &err2);
        if (ok) {
            printf("sim-software-keyboard: %s %s (hardware keyboard simulation %s)\n",
                   [udid UTF8String],
                   enabled ? "hardware-keyboard ON" : "software-keyboard ON",
                   enabled ? "enabled" : "disabled");
            any = YES;
        } else {
            fprintf(stderr, "sim-software-keyboard: %s failed: %s\n",
                    [udid UTF8String], [[err2 description] UTF8String]);
        }
    }
    if (!any) fprintf(stderr, "sim-software-keyboard: no booted device matched \"%s\"\n", [target UTF8String]);
    return any;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        @try {
            dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/CoreSimulator", RTLD_NOW);
            NSString *target = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"all";
            BOOL enabled = NO;
            if (argc > 2) {
                NSString *mode = [[NSString stringWithUTF8String:argv[2]] lowercaseString];
                enabled = [mode isEqualToString:@"on"] || [mode isEqualToString:@"1"] || [mode isEqualToString:@"true"];
            }
            unsigned char keyboardType = argc > 3 ? (unsigned char)atoi(argv[3]) : 0;
            return setHardwareKeyboard(target, enabled, keyboardType) ? 0 : 1;
        } @catch (NSException *e) {
            fprintf(stderr, "sim-software-keyboard: exception %s: %s\n",
                    [[e name] UTF8String], [[e reason] UTF8String]);
            return 1;
        }
    }
}
