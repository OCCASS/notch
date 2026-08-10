#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <unistd.h>

typedef void (^NowPlayingInfoCallback)(NSDictionary *);
typedef void (*GetNowPlayingInfoFunction)(dispatch_queue_t, NowPlayingInfoCallback);
typedef BOOL (*SendCommandFunction)(NSInteger, NSDictionary *);

@interface NotchDropMediaBridge : NSObject
+ (NSString *)snapshotJSON;
+ (BOOL)sendCommand:(NSInteger)command;
@end

__attribute__((visibility("default")))
void notchdrop_snapshot(void) {
    NSString *json = [NotchDropMediaBridge snapshotJSON];
    fprintf(stdout, "%s\n", json.UTF8String ?: "null");
    fflush(stdout);
}

__attribute__((visibility("default")))
void notchdrop_command(void) {
    const char *value = getenv("NOTCHDROP_MEDIA_COMMAND");
    NSInteger command = value ? strtol(value, NULL, 10) : -1;
    BOOL accepted = command >= 0 && [NotchDropMediaBridge sendCommand:command];
    fprintf(stdout, "%s\n", accepted ? "ok" : "failed");
    fflush(stdout);
}

@implementation NotchDropMediaBridge

+ (void *)mediaRemoteSymbol:(const char *)name {
    static void *handle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        handle = dlopen(
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            RTLD_NOW
        );
    });
    return handle ? dlsym(handle, name) : NULL;
}

+ (NSString *)snapshotJSON {
    GetNowPlayingInfoFunction getInfo = (GetNowPlayingInfoFunction)
        [self mediaRemoteSymbol:"MRMediaRemoteGetNowPlayingInfo"];
    if (!getInfo) return @"null";

    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSDictionary *information;
    getInfo(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(NSDictionary *result) {
        information = result;
        dispatch_semaphore_signal(semaphore);
    });

    dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC);
    if (dispatch_semaphore_wait(semaphore, timeout) != 0 || information.count == 0) {
        return @"null";
    }

    NSMutableDictionary *payload = [NSMutableDictionary dictionary];
    void (^copyValue)(NSString *, NSString *) = ^(NSString *target, NSString *source) {
        id value = information[source];
        if (value && value != NSNull.null) payload[target] = value;
    };

    copyValue(@"title", @"kMRMediaRemoteNowPlayingInfoTitle");
    copyValue(@"artist", @"kMRMediaRemoteNowPlayingInfoArtist");
    copyValue(@"album", @"kMRMediaRemoteNowPlayingInfoAlbum");
    copyValue(@"duration", @"kMRMediaRemoteNowPlayingInfoDuration");
    copyValue(@"playbackRate", @"kMRMediaRemoteNowPlayingInfoPlaybackRate");

    NSNumber *elapsed = information[@"kMRMediaRemoteNowPlayingInfoElapsedTime"];
    NSNumber *rate = information[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
    NSDate *timestamp = information[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
    if ([elapsed isKindOfClass:NSNumber.class]) {
        double position = elapsed.doubleValue;
        if ([rate isKindOfClass:NSNumber.class] &&
            [timestamp isKindOfClass:NSDate.class] &&
            rate.doubleValue > 0) {
            position += -timestamp.timeIntervalSinceNow * rate.doubleValue;
        }
        payload[@"elapsedTime"] = @(MAX(position, 0));
    }

    NSData *artwork = information[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
    if ([artwork isKindOfClass:NSData.class] && artwork.length > 0) {
        payload[@"artworkData"] = [artwork base64EncodedStringWithOptions:0];
    }

    Class requestClass = NSClassFromString(@"MRNowPlayingRequest");
    if (requestClass) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        id playerPath = [requestClass performSelector:NSSelectorFromString(
            @"localNowPlayingPlayerPath"
        )];
        id client = [playerPath performSelector:NSSelectorFromString(@"client")];
        id source = [client performSelector:NSSelectorFromString(@"displayName")];
        id bundleIdentifier = [client performSelector:NSSelectorFromString(
            @"bundleIdentifier"
        )];
#pragma clang diagnostic pop
        if ([source isKindOfClass:NSString.class]) payload[@"source"] = source;
        if ([bundleIdentifier isKindOfClass:NSString.class]) {
            payload[@"bundleIdentifier"] = bundleIdentifier;
        }
    }

    if (![payload[@"title"] isKindOfClass:NSString.class]) return @"null";
    NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    return json
        ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]
        : @"null";
}

+ (BOOL)sendCommand:(NSInteger)command {
    SendCommandFunction send = (SendCommandFunction)
        [self mediaRemoteSymbol:"MRMediaRemoteSendCommand"];
    if (!send) return NO;
    BOOL accepted = send(command, nil);
    usleep(200000);
    return accepted;
}

@end
