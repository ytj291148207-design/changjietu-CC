#import "SSScrollStitcher.h"
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

using SSBytes=std::vector<uint8_t>;

static CGContextRef SSContext(void *bytes,int w,int h) {
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(bytes,w,h,8,(size_t)w*4,cs,kCGImageAlphaNoneSkipLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    return ctx;
}

static NSData *SSRGBAData(UIImage *image,int *w,int *h) {
    CGImageRef cg=image.CGImage;
    if(!cg)return nil;
    int iw=(int)CGImageGetWidth(cg),ih=(int)CGImageGetHeight(cg);
    if(iw<200||ih<iw||iw>6000||ih>7000)return nil;
    NSMutableData *data=[NSMutableData dataWithLength:(size_t)iw*ih*4];
    CGContextRef ctx=SSContext(data.mutableBytes,iw,ih);
    if(!ctx)return nil;
    CGContextDrawImage(ctx,CGRectMake(0,0,iw,ih),cg);
    CGContextRelease(ctx);
    *w=iw;*h=ih;
    return data;
}

// Vertical translation search adapted from ScrollShotCC 0.1.3. Matching samples
// the green plane; the returned offset is measured in original screenshot pixels.
static int SSFindOffset(const uint8_t *a,const uint8_t *b,int w,int h,double &quality) {
    int best=0;quality=-2;
    auto test=[&](int dy,int rowStep,int colStep) {
        double sx=0,sy=0,sxx=0,syy=0,sxy=0,n=0;
        int top=std::max(h*16/100,h*16/100-dy);
        int end=std::min(std::min(top+h*32/100,h*89/100),h-dy);
        if(end<=top)return;
        for(int y=top;y<end;y+=rowStep) {
            const uint8_t *pa=a+(size_t)(y+dy)*w*4;
            const uint8_t *pb=b+(size_t)y*w*4;
            for(int x=w/16;x<w*9/10;x+=colStep) {
                double u=pa[(size_t)x*4+1],v=pb[(size_t)x*4+1];
                sx+=u;sy+=v;sxx+=u*u;syy+=v*v;sxy+=u*v;n++;
            }
        }
        if(n<16)return;
        double va=sxx-sx*sx/n,vb=syy-sy*sy/n;
        if(va<12*n||vb<12*n)return;
        double score=(sxy-sx*sy/n)/sqrt(va*vb);
        if(score>quality){quality=score;best=dy;}
    };
    int coarse=std::max(2,h/640);
    for(int d=-h*60/100;d<h*60/100;d+=coarse)test(d,std::max(2,h/320),std::max(8,w/90));
    int center=best;quality=-2;
    int refine=std::max(1,h/1800);
    for(int d=center-3*refine;d<=center+3*refine;d+=refine)test(d,std::max(1,h/720),std::max(6,w/120));
    return best;
}

@interface SSScrollStitcher ()
@property(nonatomic,strong) NSMutableData *pageData;
@property(nonatomic,strong) NSData *lastFrameData;
@property(nonatomic) NSInteger width;
@property(nonatomic) NSInteger height;
@property(nonatomic) NSInteger distance;
@property(nonatomic) NSInteger totalRows;
@property(nonatomic) NSInteger peak;
@property(nonatomic) NSInteger topInset;
@property(nonatomic,strong) NSData *topStrip;
@property(nonatomic) NSUInteger count;
@property(nonatomic) NSInteger badPairs;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL finished;
@property(nonatomic) BOOL hasMotion;
@property(nonatomic) CFTimeInterval lastMotion;
@property(nonatomic) CFTimeInterval startTime;
@end

static void SSProviderRelease(void *info,const void *data,size_t size) {
    if(info) CFRelease((CFTypeRef)info);
}

@implementation SSScrollStitcher
- (NSUInteger)frameCount{return self.count;}
- (NSInteger)contentDistance{return self.distance;}

static NSInteger SSTopInsetRows(NSInteger h) {
    NSInteger rows=0;
    @try {
        UIApplication *app=[UIApplication sharedApplication];
        CGFloat sb=app.statusBarFrame.size.height;
        CGFloat scale=UIScreen.mainScreen.nativeScale;
        if(scale<=0) scale=UIScreen.mainScreen.scale;
        if(sb>0) rows=(NSInteger)llround(sb*scale);
    } @catch (__unused NSException *e) {}
    if(rows<=0) rows=(NSInteger)llround(h*0.058);
    // Reserve the whole fixed top chrome (status bar + navigation bar/search
    // field), not just the status bar. Otherwise fast scrolls copy the fixed
    // navigation bar into the middle of the stitched image.
    NSInteger chrome=(NSInteger)llround(h*0.25);
    if(chrome>rows) rows=chrome;
    if(rows>h/3) rows=h/3;
    return rows;
}

- (void)resetCanvasWithFrame:(NSData *)frame width:(int)w height:(int)h {
    size_t rowBytes=(size_t)w*4;
    NSInteger inset=self.topInset;
    NSMutableData *canvas=[NSMutableData dataWithLength:(size_t)h*rowBytes];
    if(inset<h) {
        memcpy((uint8_t *)canvas.mutableBytes+(size_t)inset*rowBytes,
               (const uint8_t *)frame.bytes+(size_t)inset*rowBytes,
               (size_t)(h-inset)*rowBytes);
    }
    self.width=w;self.height=h;self.pageData=canvas;
    self.topStrip=[frame subdataWithRange:NSMakeRange(0,(NSUInteger)inset*rowBytes)];
}

- (void)paintTopStrip {
    if(self.topInset<=0||!self.topStrip||self.width<=0)return;
    size_t rowBytes=(size_t)self.width*4;
    size_t bytes=MIN(self.topStrip.length,rowBytes*(NSUInteger)self.topInset);
    if(bytes>self.pageData.length)bytes=self.pageData.length;
    if(bytes>0) memcpy(self.pageData.mutableBytes,self.topStrip.bytes,bytes);
}

- (BOOL)prependRows:(NSInteger)rows {
    if(rows<=0||self.width<=0)return NO;
    size_t rowBytes=(size_t)self.width*4;
    size_t oldLen=self.pageData.length;
    NSMutableData *grown=[NSMutableData dataWithLength:oldLen+(size_t)rows*rowBytes];
    if(!grown)return NO;
    memcpy((uint8_t *)grown.mutableBytes+(size_t)rows*rowBytes,self.pageData.bytes,oldLen);
    self.pageData=grown;
    self.distance+=rows;
    self.totalRows+=rows;
    return YES;
}

- (BOOL)appendImage:(UIImage *)image {
    if(self.finished||!image.CGImage)return NO;
    int w=0,h=0; NSData *frame=SSRGBAData(image,&w,&h);
    if(!frame)return NO;
    if(!self.started) {
        self.topInset=SSTopInsetRows(h);
        self.distance=0;self.peak=0;self.totalRows=h;self.count=1;
        [self resetCanvasWithFrame:frame width:w height:h];
        self.lastFrameData=frame;
        self.started=YES;self.startTime=CACurrentMediaTime();self.lastMotion=self.startTime;
        return YES;
    }
    if(w!=self.width||h!=self.height)return NO;
    double quality=-2;
    int delta=SSFindOffset((const uint8_t *)self.lastFrameData.bytes,(const uint8_t *)frame.bytes,w,h,quality);
    if(quality<0.79||abs(delta)<std::max(2,h/1200)) {
        self.badPairs++;
        if(self.distance<4&&self.badPairs>=5) {
            [self resetCanvasWithFrame:frame width:w height:h];
            self.distance=0;self.totalRows=h;self.peak=0;
            self.lastFrameData=frame;self.badPairs=0;self.count++;
            return YES;
        }
        return NO;
    }
    self.badPairs=0;
    const NSInteger maxHeight=11000; // safety cap
    NSInteger seam=0;
    if(delta>=h||-delta>=h)return NO;       // no overlap between frames
    if(delta>0) {
        seam=(h+delta)/2-delta;
        if(seam<0)seam=0;if(seam>h)seam=h;
        if(seam<self.topInset)seam=self.topInset;
    }
    CFTimeInterval now=CACurrentMediaTime();
    if(abs(delta)>6){self.lastMotion=now;self.hasMotion=YES;}
    NSInteger next=self.distance+delta;
    if(delta<0) {
        // Reverse scroll: content moved down. New frame top is above last frame.
        size_t rowBytes=(size_t)w*4;
        if(next<0) {
            NSInteger rows=-next;
            if(self.totalRows+rows>maxHeight)return NO;
            if(![self prependRows:rows])return NO;
            next=0;
            // Remember the status bar from the new top-most frame. The actual
            // canvas rows behind the bar stay blank and get filled by later
            // frames once they scroll below the bar.
            self.topStrip=[frame subdataWithRange:NSMakeRange(0,(NSUInteger)self.topInset*rowBytes)];
        }
        size_t needed=(size_t)(next+h)*rowBytes;
        if(needed>(size_t)maxHeight*rowBytes)return NO;
        if(self.pageData.length<needed)self.pageData.length=needed;
        uint8_t *dst=(uint8_t *)self.pageData.mutableBytes;
        const uint8_t *src=(const uint8_t *)frame.bytes;
        NSInteger valid=h-self.topInset;
        if(valid>0) {
            // Only rows below the status bar hold real page content. Writing
            // them over the canvas also repairs blank rows left by prepends.
            memcpy(dst+(size_t)(next+self.topInset)*rowBytes,
                   src+(size_t)self.topInset*rowBytes,(size_t)valid*rowBytes);
        }
        self.distance=next;self.lastFrameData=frame;self.count++;
        if(next+h>self.totalRows)self.totalRows=next+h;
        return YES;
    }
    // Normal downward scroll: extend the canvas at the bottom.
    if(next+h>maxHeight)return NO;
    self.peak=std::max(self.peak,next);
    if(next+seam>self.distance+h)return NO;
    size_t needed=(size_t)(next+h)*w*4;
    if(needed>(size_t)maxHeight*w*4)return NO;
    if(self.pageData.length<needed)self.pageData.length=needed;
    uint8_t *dst=(uint8_t *)self.pageData.mutableBytes;
    const uint8_t *src=(const uint8_t *)frame.bytes;
    memcpy(dst+(size_t)(next+seam)*w*4,src+(size_t)seam*w*4,(size_t)(h-seam)*w*4);
    self.distance=next;self.lastFrameData=frame;self.count++;
    if(next+h>self.totalRows)self.totalRows=next+h;
    return YES;
}

- (BOOL)shouldAutoStop {
    if(!self.hasMotion)return NO;
    NSTimeInterval idle = self.idleTimeout > 0 ? self.idleTimeout : 2.3;
    return CACurrentMediaTime()-self.lastMotion>idle || CACurrentMediaTime()-self.startTime>120.0;
}

- (void)resumeAfterPauseForDuration:(NSTimeInterval)duration {
    if(!self.started) return;
    CFTimeInterval paused=MAX(0.0,duration);
    self.startTime+=paused; // paused wall time does not consume the 120-second active limit
    self.lastMotion=CACurrentMediaTime();
}

- (UIImage *)previewImageWithMaxSize:(CGSize)maxSize {
    if(!self.started || self.finished || self.width<=0 || maxSize.width<=0 || maxSize.height<=0 || !self.pageData.length) return nil;
    [self paintTopStrip];
    size_t rowBytes=(size_t)self.width*4;
    size_t rows=(size_t)MAX(1,self.totalRows);
    if(rows>(size_t)(self.pageData.length/rowBytes)) rows=self.pageData.length/rowBytes;
    if(!rows) return nil;
    CGFloat scale=MIN(maxSize.width/(CGFloat)self.width,maxSize.height/(CGFloat)rows);
    if(scale<=0) return nil;
    size_t outW=(size_t)MAX(1.0,floor((CGFloat)self.width*scale));
    size_t outH=(size_t)MAX(1.0,floor((CGFloat)rows*scale));
    size_t sourceLength=rows*rowBytes;
    // Called on the serial frame queue; the synchronous thumbnail render completes
    // before the next append can mutate the canvas.
    CFTypeRef owner=(__bridge_retained CFTypeRef)self.pageData;
    CGDataProviderRef provider=CGDataProviderCreateWithData((void *)owner,self.pageData.bytes,sourceLength,SSProviderRelease);
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGImageRef source=CGImageCreate((size_t)self.width,rows,8,32,rowBytes,cs,kCGImageAlphaNoneSkipLast|kCGBitmapByteOrder32Big,provider,NULL,false,kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    if(!source){CGColorSpaceRelease(cs);return nil;}
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.scale=1.0;format.opaque=YES;format.preferredRange=UIGraphicsImageRendererFormatRangeStandard;
    CGSize outputSize=CGSizeMake((CGFloat)outW,(CGFloat)outH);
    UIImage *input=[UIImage imageWithCGImage:source scale:1.0 orientation:UIImageOrientationUp];
    UIImage *preview=[[[UIGraphicsImageRenderer alloc] initWithSize:outputSize format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetInterpolationQuality(context.CGContext,kCGInterpolationLow);
        [input drawInRect:CGRectMake(0,0,outputSize.width,outputSize.height)];
    }];
    CGImageRelease(source);
    CGColorSpaceRelease(cs);
    return preview;
}

- (UIImage *)finish {
    NSInteger outRows=self.totalRows>0?self.totalRows:self.height+self.distance;
    if(outRows>(NSInteger)(self.pageData.length/((size_t)self.width*4)))outRows=(NSInteger)(self.pageData.length/((size_t)self.width*4));
    if(!self.started||outRows<=0)return nil;
    [self paintTopStrip];
    self.finished=YES;
    CFTypeRef owner=(__bridge_retained CFTypeRef)self.pageData;
    CGDataProviderRef provider=CGDataProviderCreateWithData((void *)owner,self.pageData.bytes,self.pageData.length,SSProviderRelease);
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGImageRef cg=CGImageCreate(self.width,(size_t)outRows,8,32,(size_t)self.width*4,cs,kCGImageAlphaNoneSkipLast|kCGBitmapByteOrder32Big,provider,NULL,false,kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);CGDataProviderRelease(provider);
    if(!cg)return nil;
    UIImage *result=[UIImage imageWithCGImage:cg scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(cg);return result;
}
@end