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
    CGContextRef ctx=CGBitmapContextCreate(bytes,w,h,8,(size_t)w*4,cs,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little);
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

// Vertical translation search adapted from ScrollShotCC. Correlate two halves of the
// actual overlap inside the scrollable region instead of fixed screen rows; this
// rejects stationary nav/footer chrome and improves reverse-scroll stability.
static double SSZNCCRange(const uint8_t *a,const uint8_t *b,int w,int h,int dy,
                          int sampleTop,int sampleBottom,int rowStep,int colStep) {
    if(sampleBottom<=sampleTop)return -2.0;
    double sx=0,sy=0,sxx=0,syy=0,sxy=0,n=0;
    // Match on vertical edges, not raw brightness: chat apps sit on a fixed
    // gradient background, and raw-value correlation locks onto that
    // stationary gradient (dy~0), compressing reverse-scroll stitches.
    // Also skip the monitor preview rectangle (bottom-left, stationary).
    for(int y=sampleTop;y<sampleBottom;y+=rowStep) {
        if(y<1||y+dy<1)continue;
        const uint8_t *pa=a+(size_t)(y+dy)*w*4;
        const uint8_t *paUp=a+(size_t)(y+dy-1)*w*4;
        const uint8_t *pb=b+(size_t)y*w*4;
        const uint8_t *pbUp=b+(size_t)(y-1)*w*4;
        for(int x=w/16;x<w*9/10;x+=colStep) {
            if(y>h*54/100&&x<w*44/100)continue;
            double u=(double)pa[(size_t)x*4+1]-(double)paUp[(size_t)x*4+1];
            double v=(double)pb[(size_t)x*4+1]-(double)pbUp[(size_t)x*4+1];
            sx+=u;sy+=v;sxx+=u*u;syy+=v*v;sxy+=u*v;n++;
        }
    }
    if(n<16)return -2.0;
    double va=sxx-sx*sx/n,vb=syy-sy*sy/n;
    if(va<2*n||vb<2*n)return -2.0;
    return (sxy-sx*sy/n)/sqrt(va*vb);
}

// Practical canvas budget instead of the old 11,000-row hard stop. 300 MB
// keeps SpringBoard well below Jetsam limits while allowing very long
// captures (around 20-25 full screens on a 3x phone). The actual number of
// stored rows is capped at 120k to avoid overflow in image APIs.
static NSInteger SSMaxCanvasRows(int width) {
    const uint64_t budget = 300ull * 1024ull * 1024ull;
    uint64_t rowBytes = (uint64_t)MAX(width, 1) * 4ull;
    uint64_t rows = budget / MAX(rowBytes, 1ull);
    if (rows > 120000ull) rows = 120000ull;
    if (rows < 11000ull) rows = 11000ull;
    return (NSInteger)rows;
}

// Row-profile fallback matcher. ZNCC on 2D patches can fail on sparse pages
// (lots of white space, mostly text rows) or when a swipe jumps more than 45%
// of the height between accepted frames. Collapse each row to its mean green
// value and correlate the 1-D profiles across the full scrollable range; this
// gives a fast fallback that keeps the preview updating instead of freezing.
static std::vector<float> SSRowProfile(const uint8_t *frame,int w,int h,int top,int bottom) {
    std::vector<float> p;
    if(!frame||w<1||h<=top)return p;
    if(bottom>h)bottom=h;
    p.resize((size_t)(bottom-top));
    int step=std::max(2,w/120);
    for(int y=top;y<bottom;y++){
        const uint8_t *row=frame+(size_t)y*w*4;
        uint32_t sum=0;int n=0;
        int x0=(y>h*54/100)?w*44/100:w/16;
        for(int x=x0;x<w*9/10;x+=step){sum+=row[(size_t)x*4+1];n++;}
        p[(size_t)(y-top)]=n?((float)sum/n):0.0f;
    }
    return p;
}

static double SSProfileScore(const std::vector<float>&a,const std::vector<float>&b,int dy) {
    int n=(int)b.size();
    if(n<32)return -2.0;
    int lo=std::max(1,1-dy),hi=std::min(n,n-dy);
    int count=hi-lo;
    if(count<24)return -2.0;
    double sx=0,sy=0,sxx=0,syy=0,sxy=0;count=0;
    for(int i=lo;i<hi;i+=2){count++;
        double u=(double)a[(size_t)(i+dy)]-(double)a[(size_t)(i+dy-1)];
        double v=(double)b[(size_t)i]-(double)b[(size_t)(i-1)];
        sx+=u;sy+=v;sxx+=u*u;syy+=v*v;sxy+=u*v;
    }
    double va=sxx-sx*sx/count,vb=syy-sy*sy/count;
    if(va<0.02*count||vb<0.02*count)return -2.0;
    return (sxy-sx*sy/count)/sqrt(va*vb);
}

static int SSFindOffset(const uint8_t *a,const uint8_t *b,int w,int h,double &quality,int hintDelta) {
    quality=-2.0;
    const int contentTop=h*20/100;
    const int contentBottom=h*80/100;
    // Stage 1: every-row profile derivative proposes candidate offsets.
    // Stage 2: dense 2-D edge correlation verifies each candidate. Neither
    // alone survives QQ-style pages (fixed gradient + sparse bubbles):
    // profile loses x information, sparse 2-D locks onto repeated periods.
    std::vector<float> pa=SSRowProfile(a,w,h,contentTop,contentBottom);
    std::vector<float> pb=SSRowProfile(b,w,h,contentTop,contentBottom);
    int n=(int)pb.size();
    if(n<48)return 0;
    int maxD=std::min(n-24,h*45/100);
    int coarse=std::max(2,h/640);
    std::vector<std::pair<double,int>> scored;
    for(int d=-maxD;d<=maxD;d+=coarse){
        double sc=SSProfileScore(pa,pb,d);
        if(sc>-1.0)scored.push_back({sc,d});
    }
    if(scored.empty())return 0;
    std::sort(scored.begin(),scored.end(),[](const std::pair<double,int>&x,const std::pair<double,int>&y){return x.first>y.first;});
    std::vector<int> candidates;
    for(auto &pr:scored){
        bool far=true;
        for(int c:candidates)if(std::abs(c-pr.second)<=h/40)far=false;
        if(far)candidates.push_back(pr.second);
        if(candidates.size()>=4)break;
    }
    auto zncc=[&](int dy)->double{
        int lo=std::max(contentTop,contentTop-dy);
        int hi=std::min(contentBottom,contentBottom-dy);
        if(hi<=lo)return -2.0;
        int mid=lo+(hi-lo)/2;
        double s1=SSZNCCRange(a,b,w,h,dy,lo,mid,std::max(3,h/300),std::max(6,w/120));
        double s2=SSZNCCRange(a,b,w,h,dy,mid,hi,std::max(3,h/300),std::max(6,w/120));
        bool v1=s1>-1.0,v2=s2>-1.0;
        if(v1&&v2){
            double score=(s1+s2)*0.5;
            if(std::abs(s1-s2)>0.26)score-=0.07;
            return score;
        }
        if(v1)return s1-0.04;
        if(v2)return s2-0.04;
        return -2.0;
    };
    if(hintDelta!=0&&std::abs(hintDelta)<=maxD)candidates.push_back(hintDelta);
    int best=0;
    std::vector<std::pair<double,int>> verified;
    for(int cand:candidates){
        // refine candidate on profile first
        double pq=-2.0;int refined=cand;
        for(int d=cand-coarse;d<=cand+coarse;d++){
            double sc=SSProfileScore(pa,pb,d);
            if(sc>pq){pq=sc;refined=d;}
        }
        for(int d=refined-2;d<=refined+2;d++){
            double sc=zncc(d);
            if(sc>-1.0)verified.push_back({sc,d});
        }
    }
    if(verified.empty())return 0;
    double top=-2.0;
    for(auto &pr:verified)top=std::max(top,pr.first);
    // Occam: among near-best scores prefer the smallest motion. Sparse
    // gradient pages produce confident large-delta aliases; the true
    // per-frame delta is almost always the smallest plausible one.
    quality=top;best=verified[0].second;
    // Velocity continuity beats smallest-motion: on repeated-row lists a
    // fast fling aliases to a tiny delta and capture appears to stop.
    // Among near-best scores pick the one closest to the previous delta.
    for(auto &pr:verified){
        if(pr.first<top-0.03)continue;
        if(hintDelta!=0){
            if(std::abs(pr.second-hintDelta)<std::abs(best-hintDelta))best=pr.second;
        }else if(std::abs(pr.second)<std::abs(best))best=pr.second;
    }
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
@property(nonatomic) NSInteger lastDelta;
@property(nonatomic) double lastAppendTime;
@property(nonatomic) BOOL flipped;
- (BOOL)appendFrameData:(NSData *)frame width:(int)w height:(int)h;

@end

static void SSProviderRelease(void *info,const void *data,size_t size) {
    if(info) CFRelease((CFTypeRef)info);
}

static NSData *SSFlipRows(NSData *data,NSInteger w,NSInteger rows) {
    size_t rowBytes=(size_t)w*4;
    if(!data||w<=0||rows<=0||data.length<(size_t)rows*rowBytes)return data;
    NSMutableData *out=[NSMutableData dataWithLength:(size_t)rows*rowBytes];
    const uint8_t *src=(const uint8_t *)data.bytes;
    uint8_t *dst=(uint8_t *)out.mutableBytes;
    for(NSInteger y=0;y<rows;y++)
        memcpy(dst+(size_t)y*rowBytes,src+(size_t)(rows-1-y)*rowBytes,rowBytes);
    return out;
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
    NSInteger chrome=(NSInteger)llround(h*0.20);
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
    return [self appendFrameData:frame width:w height:h];
}

- (BOOL)appendPixels:(const uint8_t *)pixels bytesPerRow:(size_t)bytesPerRow width:(int)w height:(int)h {
    if(self.finished||!pixels||w<1||h<1||bytesPerRow<(size_t)w*4)return NO;
    size_t tight=(size_t)w*4;
    NSMutableData *frame=[NSMutableData dataWithLength:(size_t)h*tight];
    if(!frame)return NO;
    uint8_t *dst=(uint8_t *)frame.mutableBytes;
    for(int y=0;y<h;y++) memcpy(dst+(size_t)y*tight,pixels+(size_t)y*bytesPerRow,tight);
    return [self appendFrameData:frame width:w height:h];
}

- (BOOL)appendFrameData:(NSData *)frame width:(int)w height:(int)h {
    if(self.finished||!frame)return NO;
    if(!self.started) {
        self.topInset=SSTopInsetRows(h);
        self.distance=0;self.peak=0;self.totalRows=h;self.count=1;
        [self resetCanvasWithFrame:frame width:w height:h];
        self.lastFrameData=frame;
        self.lastDelta=0;self.lastAppendTime=CFAbsoluteTimeGetCurrent();
        self.started=YES;
        return YES;
    }
    if(w!=self.width||h!=self.height)return NO;
    if(self.flipped)frame=SSFlipRows(frame,w,h);
    double quality=-2;
    int delta=SSFindOffset((const uint8_t *)self.lastFrameData.bytes,(const uint8_t *)frame.bytes,w,h,quality,(int)self.lastDelta);
    int dead=std::max(2,h/1200);
    if(quality<0.62||abs(delta)<dead) {
        self.badPairs++;
        // Only replace the reference frame while this session has not gained
        // any real content yet. Reverse scrolling continually resets `distance`
        // to 0 after prepending, so the old `distance<4` test kept wiping out
        // the entire stitched preview after a few unmatched samples.
        if(self.count<=1&&self.badPairs>=5) {
            [self resetCanvasWithFrame:frame width:w height:h];
            self.distance=0;self.totalRows=h;self.peak=0;
            self.lastFrameData=frame;self.badPairs=0;self.count++;
            return YES;
        }
        return NO;
    }
    if(!self.flipped&&self.count<=1&&delta<0){
        // Reverse-first session: flip every frame vertically and reuse the
        // proven forward stitching path, flipping the result back at the
        // end. The old prepend-and-rewrite reverse path compounded every
        // matching error across the whole canvas.
        self.flipped=YES;
        NSData *flippedLast=SSFlipRows(self.lastFrameData,w,h);
        [self resetCanvasWithFrame:flippedLast width:w height:h];
        self.lastFrameData=flippedLast;
        frame=SSFlipRows(frame,w,h);
        delta=-delta;
        self.distance=0;self.peak=0;self.totalRows=h;
    }
    {
        // Plausibility cap: content cannot move more than ~3 screens/sec.
        // A wrong large candidate on sparse gradient pages otherwise makes
        // the canvas explode into a thin strip within seconds. Rejecting
        // keeps the reference frame, so the true delta accumulates and the
        // cap grows with elapsed time until the real match fits.
        double now=CFAbsoluteTimeGetCurrent();
        double dt=now-self.lastAppendTime;
        if(dt<0)dt=0; if(dt>1.0)dt=1.0;
        double maxDelta=h*(0.08+dt*4.0);
        if(std::abs(delta)>maxDelta&&quality<0.90&&self.badPairs<3){
            self.badPairs++;
            return NO;
        }
        self.lastAppendTime=now;
        self.lastDelta=delta;
    }
    self.badPairs=0;
    const NSInteger maxHeight=SSMaxCanvasRows(w); // dynamic memory budget, not a fixed short limit
    NSInteger seam=0;
    if(delta>=h||-delta>=h)return NO;       // no overlap between frames
    if(delta>0) {
        seam=(h+delta)/2-delta;
        if(seam<0)seam=0;if(seam>h)seam=h;
        if(seam<self.topInset)seam=self.topInset;
    }
    NSInteger next=self.distance+delta;
    if(delta<0) {
        // Backtracking/recovery pass: the current viewport moved toward the
        // canvas origin. Re-write every currently visible content row at its
        // mapped canvas position. If the user scrolls back over a bad seam and
        // then forward again, these fresh pixels replace the old overlap instead
        // of leaving the previously stitched error permanently baked in.
        size_t rowBytes=(size_t)w*4;
        NSInteger newTopRows=0;
        if(next<0) {
            newTopRows=-next;
            if(self.totalRows+newTopRows>maxHeight)return NO;
            if(![self prependRows:newTopRows])return NO;
            next=0;
            self.topStrip=[frame subdataWithRange:NSMakeRange(0,(NSUInteger)self.topInset*rowBytes)];
        }
        size_t needed=(size_t)(next+h)*rowBytes;
        if(needed>(size_t)maxHeight*rowBytes)return NO;
        if(self.pageData.length<needed)self.pageData.length=needed;
        uint8_t *dst=(uint8_t *)self.pageData.mutableBytes;
        const uint8_t *src=(const uint8_t *)frame.bytes;
        NSInteger sourceStart=self.topInset;
        // 从下往上录（反向滚动）时，底部固定栏（输入框/工具栏）不能写进
        // 画布：每 prepend 一次，上一帧写下的固定栏就被顶到中间一截，
        // 形成重复工具栏并盖住内容。只写内容区，画布底部保留首帧的底栏。
        NSInteger sourceEnd=h-h*20/100;
        NSInteger sourceRows=MAX(0,sourceEnd-sourceStart);
        NSInteger destStart=next+sourceStart;
        NSInteger canvasRows=(NSInteger)(self.pageData.length/rowBytes);
        NSInteger writableRows=MAX(0,MIN(sourceRows,canvasRows-destStart));
        if(writableRows>0 && destStart>=0) {
            memcpy(dst+(size_t)destStart*rowBytes,
                   src+(size_t)sourceStart*rowBytes,
                   (size_t)writableRows*rowBytes);
        }
        if(newTopRows>0) {
            self.topStrip=[frame subdataWithRange:NSMakeRange(0,(NSUInteger)self.topInset*rowBytes)];
        }
        self.distance=next;
        self.totalRows=MAX(self.totalRows,next+h);
        self.lastFrameData=frame;
        self.count++;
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
    NSData *previewData=self.flipped?SSFlipRows(self.pageData,self.width,(NSInteger)rows):self.pageData;
    CFTypeRef owner=(__bridge_retained CFTypeRef)previewData;
    CGDataProviderRef provider=CGDataProviderCreateWithData((void *)owner,previewData.bytes,sourceLength,SSProviderRelease);
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGImageRef source=CGImageCreate((size_t)self.width,rows,8,32,rowBytes,cs,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little,provider,NULL,false,kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    if(!source){CGColorSpaceRelease(cs);return nil;}
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.scale=1.0;format.opaque=YES;format.preferredRange=UIGraphicsImageRendererFormatRangeStandard;
    CGSize outputSize=CGSizeMake((CGFloat)outW,(CGFloat)outH);
    UIImage *input=[UIImage imageWithCGImage:source scale:1.0 orientation:UIImageOrientationUp];
    UIImage *preview=[[[UIGraphicsImageRenderer alloc] initWithSize:outputSize format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetInterpolationQuality(context.CGContext,kCGInterpolationHigh);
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
    NSData *outData=self.flipped?SSFlipRows(self.pageData,self.width,outRows):self.pageData;
    CFTypeRef owner=(__bridge_retained CFTypeRef)outData;
    CGDataProviderRef provider=CGDataProviderCreateWithData((void *)owner,outData.bytes,outData.length,SSProviderRelease);
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGImageRef cg=CGImageCreate(self.width,(size_t)outRows,8,32,(size_t)self.width*4,cs,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little,provider,NULL,false,kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);CGDataProviderRelease(provider);
    if(!cg)return nil;
    UIImage *result=[UIImage imageWithCGImage:cg scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(cg);return result;
}
@end