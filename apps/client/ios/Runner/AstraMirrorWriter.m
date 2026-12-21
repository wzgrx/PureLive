#import "AstraMirrorWriter.h"
#import <AVFoundation/AVFoundation.h>

@implementation AstraMirrorWriter {
    dispatch_queue_t _queue;
    NSURL *_url;
    dispatch_block_t _failure;
    BOOL _busy, _closing, _failed;
    AVAssetWriter *_writer;
    AVAssetWriterInput *_input;
    AVAssetWriterInputPixelBufferAdaptor *_pixels;
    CIContext *_context;
    CGRect _canvas;
    CMTime _origin, _last;
}

- (instancetype)initWithURL:(NSURL *)url failure:(dispatch_block_t)failure {
    self = [super init];
    if (self) {
        _url = url;
        _failure = [failure copy];
        _queue = dispatch_queue_create("com.mystyle.purelive.mirror.writer", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (BOOL)open:(CGSize)size {
    NSInteger width = MAX(2, 2 * lround(size.width / 2));
    NSInteger height = MAX(2, 2 * lround(size.height / 2));
    _canvas = CGRectMake(0, 0, width, height);
    _writer = [[AVAssetWriter alloc] initWithURL:_url fileType:AVFileTypeMPEG4 error:NULL];
    NSDictionary *settings = @{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(width), AVVideoHeightKey: @(height),
        AVVideoCompressionPropertiesKey: @{
            AVVideoAverageBitRateKey: @(MIN(6000000, MAX(1000000, width * height * 5))),
            AVVideoAllowFrameReorderingKey: @NO
        }
    };
    if (![_writer canApplyOutputSettings:settings forMediaType:AVMediaTypeVideo]) return NO;
    _input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
    _input.expectsMediaDataInRealTime = YES;
    _input.mediaTimeScale = 60000;
    _pixels = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:_input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(width), (id)kCVPixelBufferHeightKey: @(height),
            (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
        }];
    if (!_pixels || ![_writer canAddInput:_input]) return NO;
    [_writer addInput:_input];
    if (![_writer startWriting]) return NO;
    [_writer startSessionAtSourceTime:kCMTimeZero];
    _context = [CIContext contextWithOptions:@{kCIContextCacheIntermediates: @NO}];
    return _context != nil && _pixels.pixelBufferPool != NULL;
}

- (BOOL)append:(CIImage *)frame at:(CMTime)now {
    if (!frame) return NO;
    CGRect source = frame.extent;
    if (CGRectIsEmpty(source) || CGRectIsInfinite(source)) return NO;
    if (!_writer && ![self open:source.size]) return NO;
    if (_writer.status != AVAssetWriterStatusWriting) return NO;
    if (!_input.readyForMoreMediaData) return YES;
    CVPixelBufferRef buffer = NULL;
    CVReturn rc = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(kCFAllocatorDefault,
        _pixels.pixelBufferPool, (__bridge CFDictionaryRef)@{(id)kCVPixelBufferPoolAllocationThresholdKey: @5}, &buffer);
    if (rc == kCVReturnWouldExceedAllocationThreshold) return YES;
    if (rc != kCVReturnSuccess || !buffer) return NO;

    // Recompute from the oriented extent on every frame. An affine transform
    // also handles nonzero origins after a crop or a quarter turn.
    CGFloat scale = MIN(_canvas.size.width / source.size.width, _canvas.size.height / source.size.height);
    CGAffineTransform fit = CGAffineTransformMake(scale, 0, 0, scale,
        CGRectGetMidX(_canvas) - scale * CGRectGetMidX(source),
        CGRectGetMidY(_canvas) - scale * CGRectGetMidY(source));
    CIImage *black = [CIImage imageWithColor:[CIColor colorWithRed:0 green:0 blue:0 alpha:1]];
    CIImage *image = [[frame imageByApplyingTransform:fit] imageByCompositingOverImage:black];
    [_context render:[image imageByCroppingToRect:_canvas] toCVPixelBuffer:buffer];

    // Sender timestamps may restart when the sender replaces its capturer.
    if (!CMTIME_IS_VALID(_origin)) _origin = now;
    CMTime time = CMTimeSubtract(now, _origin);
    if (CMTIME_IS_VALID(_last) && CMTimeCompare(time, _last) <= 0) {
        time = CMTimeAdd(_last, CMTimeMake(1, 60000));
    }
    BOOL ok = [_pixels appendPixelBuffer:buffer withPresentationTime:time];
    CVPixelBufferRelease(buffer);
    if (ok) _last = time;
    return ok;
}

static CMTime MirrorNow(void) {
    return CMTimeConvertScale(CMClockGetTime(CMClockGetHostTimeClock()), 60000,
                              kCMTimeRoundingMethod_Default);
}

- (BOOL)offer:(CIImage *(^)(void))image orientation:(CGImagePropertyOrientation)orientation {
    @synchronized (self) {
        if (_closing || _busy || _failed) return NO;
        _busy = YES;
        CMTime now = MirrorNow();
        dispatch_async(_queue, ^{
            @autoreleasepool {
                BOOL ok = [self append:[image() imageByApplyingCGOrientation:orientation] at:now];
                @synchronized (self) {
                    self->_busy = NO;
                    self->_failed = !ok;
                }
                if (!ok) dispatch_async(dispatch_get_main_queue(), self->_failure);
            }
        });
        return YES;
    }
}

- (void)finish:(void (^)(BOOL))completion {
    @synchronized (self) {
        if (_closing) return;
        _closing = YES;
    }
    CMTime end = MirrorNow();
    // All accepted append operations precede this block. No new frames can
    // slip in between marking the input finished and finalizing the index.
    dispatch_async(_queue, ^{
        AVAssetWriter *writer = self->_writer;
        if (!CMTIME_IS_VALID(self->_last) || writer.status != AVAssetWriterStatusWriting) {
            if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
            completion(NO);
            return;
        }
        CMTime minimum = CMTimeAdd(self->_last, CMTimeMake(1, 30));
        [writer endSessionAtSourceTime:CMTimeMaximum(minimum, CMTimeSubtract(end, self->_origin))];
        [self->_input markAsFinished];
        [writer finishWritingWithCompletionHandler:^{
            completion(writer.status == AVAssetWriterStatusCompleted);
        }];
    });
}
@end
