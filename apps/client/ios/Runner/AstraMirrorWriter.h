#import <Foundation/Foundation.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>

// The supplied image is evaluated only for an accepted frame, off the
// WebRTC callback thread. At most one such frame is retained at a time.
@interface AstraMirrorWriter : NSObject
- (instancetype)initWithURL:(NSURL *)url failure:(dispatch_block_t)failure;
- (BOOL)offer:(CIImage *(^)(void))image orientation:(CGImagePropertyOrientation)orientation;
- (void)finish:(void (^)(BOOL saved))completion;
@end
