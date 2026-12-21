#import "AstraVideoFrames.h"
#import "GeneratedPluginRegistrant.h"
#import <Accelerate/Accelerate.h>
#import <flutter_webrtc/FlutterWebRTCPlugin.h>
#import <flutter_webrtc/FlutterRTCMediaRecorder.h>

@implementation AstraVideoFrames
- (instancetype)init {
    self = [super init];
    if (self) _selectedTexture = -1;
    return self;
}
@end

// Keep Flutter's texture ids, scheduling and raster-thread callbacks intact.
// media_kit_video 2.0.1 notifies the registry synchronously on the platform
// thread after swapping its completed frame. Its current buffer can be reused
// by a later render. Never retain the producer buffer for asynchronous work.
@interface AstraVideoTextures : NSObject <FlutterTextureRegistry>
@property(nonatomic, strong) NSObject<FlutterTextureRegistry> *engine;
@property(nonatomic, strong) AstraVideoFrames *frames;
@property(nonatomic, strong) NSMapTable<NSNumber *, NSObject<FlutterTexture> *> *sources;
@end

@implementation AstraVideoTextures
- (int64_t)registerTexture:(NSObject<FlutterTexture> *)texture {
    int64_t identity = [self.engine registerTexture:texture];
    if (identity >= 0) [self.sources setObject:texture forKey:@(identity)];
    return identity;
}

- (void)textureFrameAvailable:(int64_t)identity {
    [self.engine textureFrameAvailable:identity];
    if (![NSThread isMainThread] || identity < 0 ||
        self.frames.selectedTexture != identity || self.frames.onFrame == nil) return;
    NSObject<FlutterTexture> *texture = [self.sources objectForKey:@(identity)];
    CVPixelBufferRef buffer = [texture copyPixelBuffer];
    if (!buffer) return;
    self.frames.onFrame(identity, buffer);
    CVPixelBufferRelease(buffer);
}

- (void)unregisterTexture:(int64_t)identity {
    [self.sources removeObjectForKey:@(identity)];
    if (identity == self.frames.selectedTexture && self.frames.onRetire) {
        self.frames.onRetire(identity);
    }
    [self.engine unregisterTexture:identity];
}
@end

// Delegate all non-video registration to the registrar supplied by Flutter.
// Neither the generated registrant nor the package cache is modified.
@interface AstraVideoRegistrar : NSObject <FlutterPluginRegistrar>
@property(nonatomic, strong) NSObject<FlutterPluginRegistrar> *base;
@property(nonatomic, strong) AstraVideoTextures *video;
@end

@implementation AstraVideoRegistrar
- (int64_t)engineIdentifier { return self.base.engineIdentifier; }
- (NSObject<FlutterBinaryMessenger> *)messenger { return self.base.messenger; }
- (NSObject<FlutterTextureRegistry> *)textures { return self.video; }
- (UIViewController *)viewController { return self.base.viewController; }
- (void)registerViewFactory:(NSObject<FlutterPlatformViewFactory> *)factory withId:(NSString *)name {
    [self.base registerViewFactory:factory withId:name];
}
- (void)registerViewFactory:(NSObject<FlutterPlatformViewFactory> *)factory
                     withId:(NSString *)name
    gestureRecognizersBlockingPolicy:(FlutterPlatformViewGestureRecognizersBlockingPolicy)policy {
    [self.base registerViewFactory:factory withId:name gestureRecognizersBlockingPolicy:policy];
}
- (void)publish:(NSObject *)value { [self.base publish:value]; }
- (void)addMethodCallDelegate:(NSObject<FlutterPlugin> *)delegate channel:(FlutterMethodChannel *)channel {
    [self.base addMethodCallDelegate:delegate channel:channel];
}
- (void)addApplicationDelegate:(NSObject<FlutterPlugin> *)delegate {
    [self.base addApplicationDelegate:delegate];
}
- (void)addSceneDelegate:(NSObject<FlutterSceneLifeCycleDelegate> *)delegate {
    [self.base addSceneDelegate:delegate];
}
- (NSString *)lookupKeyForAsset:(NSString *)asset {
    return [self.base lookupKeyForAsset:asset];
}
- (NSString *)lookupKeyForAsset:(NSString *)asset fromPackage:(NSString *)package {
    return [self.base lookupKeyForAsset:asset fromPackage:package];
}
- (NSObject *)valuePublishedByPlugin:(NSString *)key {
    return [self.base valuePublishedByPlugin:key];
}
@end

@interface AstraClientRegistry : NSObject <FlutterPluginRegistry>
@property(nonatomic, strong) id<FlutterPluginRegistry> base;
@property(nonatomic, strong) AstraVideoFrames *frames;
@end

@implementation AstraClientRegistry
- (NSObject<FlutterPluginRegistrar> *)registrarForPlugin:(NSString *)name {
    NSObject<FlutterPluginRegistrar> *registrar = [self.base registrarForPlugin:name];
    if (!registrar || ![name isEqualToString:@"MediaKitVideoPlugin"]) return registrar;
    AstraVideoRegistrar *bridge = [AstraVideoRegistrar new];
    bridge.base = registrar;
    bridge.video = [AstraVideoTextures new];
    bridge.video.engine = registrar.textures;
    bridge.video.frames = self.frames;
    bridge.video.sources = [NSMapTable strongToWeakObjectsMapTable];
    return bridge;
}
- (BOOL)hasPlugin:(NSString *)key { return [self.base hasPlugin:key]; }
- (NSObject *)valuePublishedByPlugin:(NSString *)key { return [self.base valuePublishedByPlugin:key]; }
@end

// Resolve exactly one incoming track on this engine. The generic recorder
// looks for a corresponding audio track, but this connection has none.
@interface AstraMirrorMovie : NSObject <FlutterPlugin>
@property(nonatomic, weak) NSObject<FlutterBinaryMessenger> *messenger;
@property(nonatomic, strong) FlutterRTCMediaRecorder *writer;
@property(nonatomic, copy) NSString *owner;
@property(nonatomic) BOOL draining;
@end

@implementation AstraMirrorMovie
+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    AstraMirrorMovie *movie = [AstraMirrorMovie new];
    movie.messenger = registrar.messenger;
    FlutterMethodChannel *channel = [FlutterMethodChannel
        methodChannelWithName:@"astra/mirror_movie" binaryMessenger:registrar.messenger];
    [registrar addMethodCallDelegate:movie channel:channel];
    [registrar publish:movie];
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
    if (![call.arguments isKindOfClass:NSDictionary.class]) {
        result(FlutterMethodNotImplemented);
        return;
    }
    NSDictionary *args = call.arguments;
    NSString *owner = args[@"owner"];
    if (![owner isKindOfClass:NSString.class] || !owner.length) {
        result([FlutterError errorWithCode:@"owner" message:@"Missing recording id" details:nil]);
        return;
    }
    if ([call.method isEqualToString:@"stop"]) {
        if (![owner isEqualToString:self.owner] || self.draining || !self.writer) {
            result([FlutterError errorWithCode:@"inactive" message:@"Recording ended" details:nil]);
            return;
        }
        FlutterRTCMediaRecorder *writer = self.writer;
        self.owner = nil;
        self.writer = nil;
        // Detach synchronously before examining the writer, which is created
        // lazily on the first frame. A stop on a nil AVAssetWriter never calls back.
        [writer.videoTrack removeRenderer:writer];
        writer.videoTrack = nil;
        if (!writer.assetWriter || writer.assetWriter.status != AVAssetWriterStatusWriting) {
            result([FlutterError errorWithCode:@"no_frame" message:@"No video frame" details:nil]);
            return;
        }
        self.draining = YES;
        [writer stop:^(id status) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.draining = NO;
                result(status);
            });
        }];
        return;
    }
    if (![call.method isEqualToString:@"start"]) {
        result(FlutterMethodNotImplemented);
        return;
    }
    NSString *path = args[@"path"], *peer = args[@"peer"], *track = args[@"track"];
    if (self.writer || self.draining || ![path isKindOfClass:NSString.class] ||
        ![peer isKindOfClass:NSString.class] || !peer.length ||
        ![track isKindOfClass:NSString.class] || !track.length ||
        [owner rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location != NSNotFound ||
        ![path.lastPathComponent isEqualToString:[NSString stringWithFormat:@"%@.mp4.part",owner]] ||
        ![path.stringByResolvingSymlinksInPath hasPrefix:
            [NSHomeDirectory().stringByResolvingSymlinksInPath stringByAppendingString:@"/"]] ||
        [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        result([FlutterError errorWithCode:@"destination" message:@"Recording unavailable" details:nil]);
        return;
    }
    NSObject<FlutterBinaryMessenger> *messenger = self.messenger;
    FlutterWebRTCPlugin *plugin = messenger ? [FlutterWebRTCPlugin instanceForMessenger:messenger] : nil;
    NSArray<RTCRtpReceiver *> *receivers = plugin.peerConnections[peer].receivers;
    RTCMediaStreamTrack *video = receivers.firstObject.track;
    if (receivers.count != 1 || ![video isKindOfClass:RTCVideoTrack.class] ||
        ![video.trackId isEqualToString:track]) {
        result([FlutterError errorWithCode:@"not_ready" message:@"Incoming video unavailable" details:nil]);
        return;
    }
    self.owner = owner;
    self.writer = [[FlutterRTCMediaRecorder alloc] initWithVideoTrack:(RTCVideoTrack *)video
        audioTrack:nil outputFile:[NSURL fileURLWithPath:path]];
    result(nil);
}

- (void)detachFromEngineForRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    FlutterRTCMediaRecorder *writer = self.writer;
    self.writer = nil;
    self.owner = nil;
    [writer.videoTrack removeRenderer:writer];
    writer.videoTrack = nil;
    if (writer.assetWriter.status == AVAssetWriterStatusWriting) {
        [writer stop:^(id status) {}];
    }
}
@end

void AstraRegisterClientPlugins(id<FlutterPluginRegistry> registry, AstraVideoFrames *frames) {
    AstraClientRegistry *client = [AstraClientRegistry new];
    client.base = registry;
    client.frames = frames;
    [GeneratedPluginRegistrant registerWithRegistry:client];
    NSObject<FlutterPluginRegistrar> *registrar = [registry registrarForPlugin:@"AstraMirrorMovie"];
    if (registrar) [AstraMirrorMovie registerWithRegistrar:registrar];
}

// The software renderer exposes bgr0 in a BGRA buffer. Set the unused fourth
// byte only on the private destination so AVKit always receives opaque pixels.
BOOL AstraCopyPicturePixels(CVPixelBufferRef source, CVPixelBufferRef target) {
    if (CVPixelBufferGetPixelFormatType(source) != kCVPixelFormatType_32BGRA ||
        CVPixelBufferGetPixelFormatType(target) != kCVPixelFormatType_32BGRA ||
        CVPixelBufferLockBaseAddress(source, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) {
        return NO;
    }
    if (CVPixelBufferLockBaseAddress(target, 0) != kCVReturnSuccess) {
        CVPixelBufferUnlockBaseAddress(source, kCVPixelBufferLock_ReadOnly);
        return NO;
    }
    vImage_Buffer in = { CVPixelBufferGetBaseAddress(source), CVPixelBufferGetHeight(source),
                         CVPixelBufferGetWidth(source), CVPixelBufferGetBytesPerRow(source) };
    vImage_Buffer out = { CVPixelBufferGetBaseAddress(target), CVPixelBufferGetHeight(target),
                          CVPixelBufferGetWidth(target), CVPixelBufferGetBytesPerRow(target) };
    BOOL ok = in.data && out.data;
    BOOL scale = in.width != out.width || in.height != out.height;
    if (ok && scale) {
        ok = vImageScale_ARGB8888(&in, &out, NULL, kvImageNoFlags) == kvImageNoError;
    }
    if (ok) {
        for (size_t y = 0; y < out.height; y++) {
            uint32_t *to = (uint32_t *)((uint8_t *)out.data + y * out.rowBytes);
            const uint32_t *from = scale ? to :
                (const uint32_t *)((uint8_t *)in.data + y * in.rowBytes);
            for (size_t x = 0; x < out.width; x++) to[x] = from[x] | 0xff000000u;
        }
    }
    CVPixelBufferUnlockBaseAddress(target, 0);
    CVPixelBufferUnlockBaseAddress(source, kCVPixelBufferLock_ReadOnly);
    return ok;
}

void AstraPresentImmediately(CMSampleBufferRef sample) {
    CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sample, true);
    if (attachments && CFArrayGetCount(attachments)) {
        CFMutableDictionaryRef fields = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(attachments, 0);
        CFDictionarySetValue(fields, kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
    }
}
