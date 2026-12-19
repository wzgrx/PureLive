#import <Flutter/Flutter.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreMedia/CoreMedia.h>

NS_ASSUME_NONNULL_BEGIN

/// Hand off complete video frames from the active media output only. The
/// consumer must finish reading or copying the current buffer before returning.
@interface AstraVideoFrames : NSObject
@property(nonatomic) int64_t selectedTexture;
@property(nonatomic, copy, nullable) void (^onFrame)(int64_t, CVPixelBufferRef);
@property(nonatomic, copy, nullable) void (^onRetire)(int64_t);
@end

void AstraRegisterClientPlugins(id<FlutterPluginRegistry> registry, AstraVideoFrames *frames);

BOOL AstraCopyPicturePixels(CVPixelBufferRef source, CVPixelBufferRef target);
void AstraPresentImmediately(CMSampleBufferRef sample);

NS_ASSUME_NONNULL_END
