// Run the iOS encoder on the Apple build host, without Flutter, a network or a camera.
#import "AstraMirrorWriter.h"
#import <AVFoundation/AVFoundation.h>
#import <unistd.h>
#import <string.h>

static void requireCheck(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "Mirror movie: %s\n", message);
        exit(1);
    }
}

static BOOL finish(AstraMirrorWriter *writer) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block BOOL saved = NO;
    [writer finish:^(BOOL ok) {
        saved = ok;
        dispatch_semaphore_signal(done);
    }];
    requireCheck(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC)) == 0,
                 "finish timed out");
    return saved;
}

static char color(CVPixelBufferRef buffer, int x, int y) {
    const uint8_t *bytes = CVPixelBufferGetBaseAddress(buffer);
    const uint8_t *p = bytes + y * CVPixelBufferGetBytesPerRow(buffer) + x * 4;
    if (p[2] > 150 && p[0] < 80) return 'R';
    if (p[0] > 150 && p[2] < 80) return 'B';
    if (p[0] + p[1] + p[2] < 90) return '-';
    return '?';
}

static void verify(NSURL *url) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    NSArray *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
    requireCheck(tracks.count == 1 && [asset tracksWithMediaType:AVMediaTypeAudio].count == 0,
                 "expected one silent video");
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:tracks[0]
        outputSettings:@{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)}];
    [reader addOutput:output];
    requireCheck([reader startReading], "cannot decode movie");
    // Left edge, upper left of center, lower right of center, right edge.
    const char *expected[] = {"RRBB", "-RB-", "BBRR", "-BR-", "-RB-"};
    int count = 0;
    CMTime last = kCMTimeInvalid;
    CMSampleBufferRef sample;
    while ((sample = [output copyNextSampleBuffer])) {
        CVPixelBufferRef frame = CMSampleBufferGetImageBuffer(sample);
        requireCheck(frame && CVPixelBufferGetWidth(frame) == 320 && CVPixelBufferGetHeight(frame) == 180,
                     "canvas changed");
        CMTime time = CMSampleBufferGetPresentationTimeStamp(sample);
        requireCheck(CMTIME_IS_NUMERIC(time) && (!count || CMTimeCompare(time, last) > 0), "bad time");
        last = time;
        requireCheck(CVPixelBufferLockBaseAddress(frame, kCVPixelBufferLock_ReadOnly) == kCVReturnSuccess,
                     "frame readback");
        char layout[] = {color(frame, 16, 90), color(frame, 140, 40),
                         color(frame, 180, 140), color(frame, 304, 90), 0};
        CVPixelBufferUnlockBaseAddress(frame, kCVPixelBufferLock_ReadOnly);
        CFRelease(sample);
        printf("Mirror frame %d %s at %.4fs\n", count, layout, CMTimeGetSeconds(time));
        requireCheck(count < 5 && !strcmp(layout, expected[count]), "unexpected orientation or letterbox");
        count++;
    }
    requireCheck(reader.status == AVAssetReaderStatusCompleted && count == 5, "incomplete movie");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        requireCheck(argc == 2, "expected output path");
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];
        dispatch_block_t fail = ^{ requireCheck(NO, "encoding failed"); };
        AstraMirrorWriter *empty = [[AstraMirrorWriter alloc] initWithURL:url failure:fail];
        requireCheck(!finish(empty) && ![NSFileManager.defaultManager fileExistsAtPath:url.path], "empty take");
        AstraMirrorWriter *movie = [[AstraMirrorWriter alloc] initWithURL:url failure:fail];
        CIImage *red = [CIImage imageWithColor:[CIColor colorWithRed:1 green:0 blue:0 alpha:1]];
        CIImage *blue = [CIImage imageWithColor:[CIColor colorWithRed:0 green:0 blue:1 alpha:1]];
        CIImage *landscape = [[red imageByCroppingToRect:CGRectMake(0, 0, 160, 180)]
            imageByCompositingOverImage:[blue imageByCroppingToRect:CGRectMake(0, 0, 320, 180)]];
        CIImage *portrait = [[red imageByCroppingToRect:CGRectMake(0, 160, 180, 160)]
            imageByCompositingOverImage:[blue imageByCroppingToRect:CGRectMake(0, 0, 180, 320)]];
        CGImagePropertyOrientation rotations[] = { kCGImagePropertyOrientationUp, kCGImagePropertyOrientationRight,
            kCGImagePropertyOrientationDown, kCGImagePropertyOrientationLeft, kCGImagePropertyOrientationUp };
        for (int i = 0; i < 5; i++) {
            CIImage *image = i == 4 ? portrait : landscape;
            int attempts = 0;
            while (![movie offer:^CIImage *{ return image; } orientation:rotations[i]]) {
                requireCheck(++attempts < 500, "encoder did not accept frame");
                usleep(10000);
            }
            if (i != 4) usleep(100000);
        }
        // Stop immediately after offering the final frame. It must still be in the file.
        requireCheck(finish(movie), "failed finalization");
        requireCheck(![movie offer:^CIImage *{ return landscape; } orientation:kCGImagePropertyOrientationUp],
                     "accepted frame after finish");
        NSURL *published = [url URLByDeletingPathExtension];
        requireCheck([NSFileManager.defaultManager moveItemAtURL:url toURL:published error:NULL], "publish");
        verify(published);
    }
    return 0;
}
