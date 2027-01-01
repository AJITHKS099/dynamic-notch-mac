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
static void (*Clients)(dispatch_queue_t, void (^)(CFArrayRef));
static void (*StateFor)(id, id, dispatch_queue_t, void (^)(uint32_t));
static void (*InfoFor)(id, id, Boolean, dispatch_queue_t, void (^)(CFDictionaryRef));
static int (*PidOf)(id);
static CFStringRef (*ParentOf)(id), (*TitleOf)(id);
static void put(NSDictionary *d);
static NSString *lastArt;
static id shown;        // The player on show, if it is not the one macOS names.
static NSString *last;  // The key of the player told of last.
static NSDictionary *said;
static unsigned long asked, answered;
static NSNumber *canNext, *canPrevious;  // Unknown until the player has answered.
static void tell(BOOL always);

/// A single video in a browser knows no next one, and macOS drops the command without a word.
static void askCommands(void) {
    if (!Commands || !Origin || !CommandOf || !EnabledOf) return;
    if (shown) return;  // The answer would be about another player.
    Commands(Origin(), dispatch_get_main_queue(), ^(CFArrayRef list) {
        if (shown) return;
        BOOL next = NO, previous = NO;
        for (id c in (__bridge NSArray *)list) {
            if (!EnabledOf(c)) continue;
            if (CommandOf(c) == 4) next = YES;
            if (CommandOf(c) == 5) previous = YES;
        }
        if (canNext && canNext.boolValue == next && canPrevious.boolValue == previous) return;
        canNext = @(next);
        canPrevious = @(previous);
        tell(YES);
    });
}

static NSString *name(id client) { return client ? (__bridge NSString *)Bundle(client) : nil; }
/// Web apps from Safari all have the same bundle, but each its own process.
static NSString *key(id client) { return client ? [NSString stringWithFormat:@"%d %@", PidOf(client), name(client)] : nil; }

/// The sound of a new message is a player too for macOS: two seconds long, with the site's address for a title.
static BOOL chime(NSDictionary *i) {
    NSString *title = i[@"kMRMediaRemoteNowPlayingInfoTitle"], *artist = i[@"kMRMediaRemoteNowPlayingInfoArtist"];
    NSNumber *n = i[@"kMRMediaRemoteNowPlayingInfoDuration"];
    double length = [n isKindOfClass:NSNumber.class] && isfinite(n.doubleValue) ? n.doubleValue : 0;
    if (length > 0) return length <= 5;
    // At the very start the length is not known yet.
    return [title isKindOfClass:NSString.class] && !([artist isKindOfClass:NSString.class] && artist.length) && [title rangeOfString:@"^[a-z0-9-]+(\\.[a-z0-9-]+)+$" options:NSRegularExpressionSearch].length > 0;
}

/// Tells the app once that a message made its sound, and whose it was. macOS shows no banner at all for some web apps,
/// so this is the only sign of their messages. The length has to be known, or a voice message would count as well.
static void heard(id client, NSDictionary *i) {
    static BOOL during = NO;
    if (!client) { during = NO; return; }
    double length = [i[@"kMRMediaRemoteNowPlayingInfoDuration"] doubleValue];
    if (during || !(length > 0 && length <= 2.5)) return;
    during = YES;
    // macOS can report one sound twice, such as when the page comes to the front.
    static NSDate *before;
    NSDate *at = i[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
    if ([at isKindOfClass:NSDate.class]) { if ([at isEqual:before]) return; before = at; }
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject:@YES forKey:@"chime"];
    NSString *app = ParentOf ? (__bridge NSString *)ParentOf(client) : nil, *called = TitleOf ? (__bridge NSString *)TitleOf(client) : nil;
    d[@"bundle"] = app.length ? app : name(client);
    if (called.length) d[@"name"] = called;
    id site = i[@"kMRMediaRemoteNowPlayingInfoTitle"];
    if ([site isKindOfClass:NSString.class]) d[@"site"] = site;
    put(d);
}

/// A messenger. Its voice messages show while they play, but afterwards the music before them counts again.
static BOOL talks(id client) {
    if (!client) return NO;
    NSString *all = [NSString stringWithFormat:@"%@ %@", TitleOf ? (__bridge NSString *)TitleOf(client) : @"", name(client)].lowercaseString;
    for (NSString *n in @[@"whatsapp", @"telegram", @"signal", @"messenger", @"mobilesms"]) if ([all containsString:n]) return YES;
    return NO;
}

/// macOS names one player, and keeps to it when it has ended: after a voice message it is still the messenger, while
/// the music plays on. So if that one is silent, this looks for one that plays. With none, the last one stays.
/// Gives nil for the player that macOS names, and NSNull when there is only the sound of a message.
static void choose(void (^done)(id other)) {
    if (!Clients || !StateFor || !InfoFor || !PidOf || !Origin || !Client || !Bundle) return done(nil);
    dispatch_queue_t q = dispatch_get_main_queue();
    __block BOOL over = NO;
    void (^end)(id) = ^(id c) { if (!over) { over = YES; done(c); } };
    // Should macOS not answer, its own choice stands.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), q, ^{ end(nil); });
    Info(q, ^(CFDictionaryRef rawInfo) {
        NSDictionary *info = [(__bridge NSDictionary *)rawInfo copy];
        BOOL ring = chime(info);
        Playing(q, ^(Boolean playing) {
            if (!playing || !ring) heard(nil, nil);
            if (playing && !ring) return end(nil);
            Client(q, ^(id named) {
                if (playing && ring) heard(named, info);
                BOOL sound = ring || talks(named);
                Clients(q, ^(CFArrayRef raw) {
                    NSArray *all = [(__bridge NSArray *)raw copy];
                    NSMutableArray *live = [NSMutableArray array], *rest = [NSMutableArray array];
                    dispatch_group_t g = dispatch_group_create();
                    for (id c in all) {
                        if ([key(c) isEqual:key(named)]) continue;
                        dispatch_group_enter(g);
                        StateFor(c, Origin(), q, ^(uint32_t state) {
                            if (state != 1 && state != 2) return dispatch_group_leave(g);
                            InfoFor(c, Origin(), NO, q, ^(CFDictionaryRef i) {
                                NSDictionary *what = (__bridge NSDictionary *)i;
                                if (!chime(what) && (state == 1 || (!talks(c) && what[@"kMRMediaRemoteNowPlayingInfoTitle"]))) [state == 1 ? live : rest addObject:c];
                                dispatch_group_leave(g);
                            });
                        });
                    }
                    dispatch_group_notify(g, q, ^{
                        for (id c in live) if ([key(c) isEqual:last]) return end(c);
                        if (live.count) return end(live.firstObject);
                        if (last && ![last isEqual:key(named)]) for (id c in all) if ([key(c) isEqual:last]) return end(c);
                        // After a message any player that waits is better than the message.
                        end(sound ? rest.firstObject ?: NSNull.null : nil);
                    });
                });
            });
        });
    });
}

static void put(NSDictionary *d) {
    NSData *j = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
    if (!j) return;
    fwrite(j.bytes, 1, j.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

/// `always` is off for the regular look, which only speaks up when something is different.
static void tell(BOOL always) {
    unsigned long mine = ++asked;
    choose(^(id other) {
        dispatch_queue_t q = dispatch_get_main_queue();
        void (^with)(NSDictionary *, BOOL, id) = ^(NSDictionary *i, BOOL playing, id client) {
            NSString *bundle = Bundle ? name(client) : nil;
            // A later look was faster.
            if (mine < answered) return;
            answered = mine;
            if (other || shown) canNext = canPrevious = nil;
            shown = other;
            if (client && PidOf && Bundle && !talks(client)) last = key(client);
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
            d[@"playing"] = @(playing);
            if (canNext) d[@"next"] = canNext;
            if (canPrevious) d[@"previous"] = canPrevious;
            if (bundle) d[@"bundle"] = bundle;
            // A web page plays in a helper, which says whose it is.
            NSString *app = client && ParentOf ? (__bridge NSString *)ParentOf(client) : nil;
            if (app.length) d[@"app"] = app;
            if (other) d[@"far"] = @YES;
            NSData *art = get(@"ArtworkData");
            BOOL has = [art isKindOfClass:NSData.class] && art.length > 0 && art.length < 8000000;
            if (has) d[@"artId"] = [NSString stringWithFormat:@"%lu-%@", (unsigned long)art.length, d[@"title"]];
            if (!always && [d isEqual:said]) return;
            said = [d copy];
            if (has && ![d[@"artId"] isEqual:lastArt]) d[@"art"] = [art base64EncodedStringWithOptions:0];
            lastArt = d[@"artId"];  // Without one the app has dropped its picture too, so the same one has to go out again.
            put(d);
        };
        if (other == NSNull.null) return with(@{}, NO, nil);  // Sent with `far`: the keys must not play the message again.
        if (other) {
            StateFor(other, Origin(), q, ^(uint32_t state) {
                InfoFor(other, Origin(), YES, q, ^(CFDictionaryRef raw) { with([(__bridge NSDictionary *)raw copy], state == 1, other); });
            });
            return;
        }
        Info(q, ^(CFDictionaryRef raw) {
            NSDictionary *i = [(__bridge NSDictionary *)raw copy];
            Playing(q, ^(Boolean playing) {
                if (Client && Bundle) Client(q, ^(id c) { with(i, playing, c); });
                else with(i, playing, nil);
            });
        });
    });
}

/// The regular look. macOS says little about players other than the one it names.
static void look(void) {
    choose(^(id other) { if (other || shown) tell(NO); });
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
        Clients = h ? dlsym(h, "MRMediaRemoteGetNowPlayingClients") : NULL;
        StateFor = h ? dlsym(h, "MRMediaRemoteGetPlaybackStateForClient") : NULL;
        InfoFor = h ? dlsym(h, "MRMediaRemoteGetNowPlayingInfoForClient") : NULL;
        ParentOf = h ? dlsym(h, "MRNowPlayingClientGetParentAppBundleIdentifier") : NULL;
        TitleOf = h ? dlsym(h, "MRNowPlayingClientGetDisplayName") : NULL;
        PidOf = h ? dlsym(h, "MRNowPlayingClientGetProcessIdentifier") : NULL;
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
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ due = NO; tell(YES); askCommands(); });
                });
            }];
        }
        [NSThread detachNewThreadWithBlock:^{
            char line[64];
            while (fgets(line, sizeof line, stdin)) {
                double n = atof(line + 1);
                char what = line[0];
                dispatch_async(dispatch_get_main_queue(), ^{
                    // macOS hands every command to the player it names, which must not start by mistake.
                    if (what == 'c' && Send && !shown) Send((uint32_t)n, NULL);
                    if (what == 's' && Seek && !shown) Seek(n);
                    if (what == '?') tell(YES);
                });
            }
            exit(0);  // The app is gone.
        }];
        // A player can offer more a moment after it has started.
        [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t) { askCommands(); }];
        [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { look(); }];
        tell(YES);
        askCommands();
        CFRunLoopRun();
    }
}
