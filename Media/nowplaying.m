// Reads what is playing. Since macOS 15.4 only programs that come with macOS may ask, so the app has the Mac's
// own perl load this small library. One JSON line per change goes out; commands come in, one per line.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <unistd.h>

static void (*Info)(dispatch_queue_t, void (^)(CFDictionaryRef));
static void (*Playing)(dispatch_queue_t, void (^)(Boolean));
static void (*Client)(dispatch_queue_t, void (^)(id));
static CFStringRef (*Bundle)(id);
static Boolean (*Send)(uint32_t, CFDictionaryRef);
static void (*Seek)(double);
static void (*Commands)(id, dispatch_queue_t, void (^)(CFArrayRef));
static id (*Origin)(void);
static uint32_t (*CommandOf)(id);
static Boolean (*EnabledOf)(id);
static NSString *lastArt;
static NSNumber *canNext, *canPrevious;  // Unknown until the player has answered.
static void tell(void);

/// A single video in a browser knows no next one, and macOS drops the command without a word.
static void askCommands(void) {
    if (!Commands || !Origin || !CommandOf || !EnabledOf) return;
    Commands(Origin(), dispatch_get_main_queue(), ^(CFArrayRef list) {
        BOOL next = NO, previous = NO;
        for (id c in (__bridge NSArray *)list) {
            if (!EnabledOf(c)) continue;
            if (CommandOf(c) == 4) next = YES;
            if (CommandOf(c) == 5) previous = YES;
        }
        if (canNext && canNext.boolValue == next && canPrevious.boolValue == previous) return;
        canNext = @(next);
        canPrevious = @(previous);
        tell();
    });
}

static void put(NSDictionary *d) {
    NSData *j = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
    if (!j) return;
    fwrite(j.bytes, 1, j.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void tell(void) {
    dispatch_queue_t q = dispatch_get_main_queue();
    Info(q, ^(CFDictionaryRef raw) {
        NSDictionary *i = [(__bridge NSDictionary *)raw copy];
        Playing(q, ^(Boolean playing) {
            void (^out)(NSString *) = ^(NSString *bundle) {
                NSMutableDictionary *d = [NSMutableDictionary dictionary];
                id (^get)(NSString *) = ^id(NSString *k) { return i[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:k]]; };
                NSDictionary *names = @{@"title": @"Title", @"artist": @"Artist", @"album": @"Album"};
                for (NSString *k in names) if ([get(names[k]) isKindOfClass:NSString.class]) d[k] = get(names[k]);
                NSDictionary *nums = @{@"duration": @"Duration", @"elapsed": @"ElapsedTime"};
                for (NSString *k in nums) {
                    NSNumber *n = get(nums[k]);
                    if ([n isKindOfClass:NSNumber.class] && isfinite(n.doubleValue)) d[k] = n;
                }
                NSDate *at = get(@"Timestamp");
                if ([at isKindOfClass:NSDate.class]) d[@"at"] = @(at.timeIntervalSince1970);
                d[@"playing"] = @(playing ? YES : NO);
                if (canNext) d[@"next"] = canNext;
                if (canPrevious) d[@"previous"] = canPrevious;
                if (bundle) d[@"bundle"] = bundle;
                NSData *art = get(@"ArtworkData");
                if ([art isKindOfClass:NSData.class] && art.length > 0 && art.length < 8000000) {
                    NSString *id = [NSString stringWithFormat:@"%lu-%@", (unsigned long)art.length, d[@"title"]];
                    d[@"artId"] = id;
                    if (![id isEqual:lastArt]) d[@"art"] = [art base64EncodedStringWithOptions:0];
                    lastArt = id;
                } else lastArt = nil;  // The app has dropped its picture too, so the same one has to go out again.
                put(d);
            };
            if (Client && Bundle) Client(q, ^(id c) { out(c ? (__bridge NSString *)Bundle(c) : nil); });
            else out(nil);
        });
    });
}

__attribute__((visibility("default"))) void notch_media(void) {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        void (*Register)(dispatch_queue_t) = h ? dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
        Info = h ? dlsym(h, "MRMediaRemoteGetNowPlayingInfo") : NULL;
        Playing = h ? dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
        Client = h ? dlsym(h, "MRMediaRemoteGetNowPlayingClient") : NULL;
        Bundle = h ? dlsym(h, "MRNowPlayingClientGetBundleIdentifier") : NULL;
        Send = h ? dlsym(h, "MRMediaRemoteSendCommand") : NULL;
        Seek = h ? dlsym(h, "MRMediaRemoteSetElapsedTime") : NULL;
        Commands = h ? dlsym(h, "MRMediaRemoteGetSupportedCommandsForOrigin") : NULL;
        Origin = h ? dlsym(h, "MRMediaRemoteGetLocalOrigin") : NULL;
        CommandOf = h ? dlsym(h, "MRMediaRemoteCommandInfoGetCommand") : NULL;
        EnabledOf = h ? dlsym(h, "MRMediaRemoteCommandInfoGetEnabled") : NULL;
        if (!Info || !Playing || !Register) {
            put(@{@"error": @"MediaRemote is missing"});
            exit(1);
        }
        Register(dispatch_get_main_queue());
        __block BOOL due = NO;
        for (NSString *n in @[@"InfoDidChange", @"ApplicationIsPlayingDidChange", @"ApplicationDidChange"]) {
            [NSNotificationCenter.defaultCenter addObserverForName:[NSString stringWithFormat:@"kMRMediaRemoteNowPlaying%@Notification", n] object:nil queue:nil usingBlock:^(NSNotification *x) {
                // Several come at once.
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (due) return;
                    due = YES;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ due = NO; tell(); askCommands(); });
                });
            }];
        }
        [NSThread detachNewThreadWithBlock:^{
            char line[64];
            while (fgets(line, sizeof line, stdin)) {
                double n = atof(line + 1);
                if (line[0] == 'c' && Send) Send((uint32_t)n, NULL);
                if (line[0] == 's' && Seek) Seek(n);
                if (line[0] == '?') dispatch_async(dispatch_get_main_queue(), ^{ tell(); });
            }
            exit(0);  // The app is gone.
        }];
        // A player can offer more a moment after it has started.
        [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t) { askCommands(); }];
        tell();
        askCommands();
        CFRunLoopRun();
    }
}
