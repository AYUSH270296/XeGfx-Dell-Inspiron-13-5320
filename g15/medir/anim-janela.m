// anim <vazia|texto> <mover|mudar|parada> <segundos>: GPU do app (carimbos dos envios) e GPU total (debug.xegfx_busy)
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <sys/sysctl.h>
#include <sys/resource.h>
#import <objc/runtime.h>
static NSLock *lk; static double gT; static int gN; static IMP ocommit; static double gMax;
static void mc(id<MTLCommandBuffer> cb, SEL c) { [cb addCompletedHandler:^(id<MTLCommandBuffer> b) { double g = b.GPUEndTime - b.GPUStartTime; [lk lock]; gT += g; gN++; if (g > gMax) gMax = g; [lk unlock]; }]; ((void (*)(id, SEL))ocommit)(cb, c); }
static long long sc(const char *n) { long long v = 0; size_t l = sizeof v; if (sysctlbyname(n, &v, &l, NULL, 0)) return -1; return l == 4 ? (v & 0xffffffff) : v; }
static double busy(void) { char b[512] = {0}; size_t l = sizeof b - 1; if (sysctlbyname("debug.xegfx_busy", b, &l, NULL, 0)) return 0; char *p = strstr(b, "render "); return p ? atof(p + 7) / 1e6 : 0; }
static double ebn(const char *k) { static char b[1024]; size_t l = sizeof b - 1; memset(b, 0, sizeof b); if (sysctlbyname("debug.xegfx_eb", b, &l, NULL, 0)) return 0; char *p = strstr(b, k); return p ? atof(p + strlen(k)) : 0; }
static double act(void) { char b[256] = {0}; size_t l = sizeof b - 1; if (sysctlbyname("debug.xegfx_freq", b, &l, NULL, 0)) return 0; return atof(b + 4); }
static double cpu(void) { struct rusage r; getrusage(RUSAGE_SELF, &r); return (r.ru_utime.tv_sec + r.ru_stime.tv_sec) * 1e3 + (r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e3; }
static IMP olog; static __weak NSWindow *gW;
static id mlog(id d, SEL c, MTLTextureDescriptor *t, IOSurfaceRef sfc, NSUInteger p) { NSWindow *w = gW; fprintf(stderr, "SURF %u %lux%lu janela %.0fx%.0f sobra %.0f %.0f\n", IOSurfaceGetID(sfc), t.width, t.height, w.frame.size.width * 2, w.frame.size.height * 2, t.width - w.frame.size.width * 2, t.height - w.frame.size.height * 2); return ((id (*)(id, SEL, id, IOSurfaceRef, NSUInteger))olog)(d, c, t, sfc, p); }
static CALayer *troca; static IOSurfaceRef par[2];
static IOSurfaceRef sf(size_t w, size_t h, uint32_t cor) { size_t bpr = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, w * 4); IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef)@{(id)kIOSurfaceWidth:@(w), (id)kIOSurfaceHeight:@(h), (id)kIOSurfaceBytesPerElement:@4, (id)kIOSurfaceBytesPerRow:@(bpr), (id)kIOSurfacePixelFormat:@((uint32_t)'BGRA')});
  IOSurfaceLock(s, 0, NULL); uint32_t *p = IOSurfaceGetBaseAddress(s); for (size_t i = 0; i < bpr / 4 * h; i++) p[i] = cor; IOSurfaceUnlock(s, 0, NULL); return s; }
@interface Liso : NSView @end
@implementation Liso - (BOOL)isOpaque { return YES; } - (void)drawRect:(NSRect)r { [NSColor.windowBackgroundColor setFill]; NSRectFill(r); } @end
@interface P : NSObject { @public NSWindow *w; NSRect a, b; int n, modo; CADisplayLink *l; } @end
@implementation P - (void)passo:(CADisplayLink *)x { n++; double k = 0.5 - 0.5 * cos(n * 0.05);
  if (modo == 0) [w setFrameOrigin:NSMakePoint(round(a.origin.x + k * (b.size.width - a.size.width)), round(a.origin.y + k * (b.size.height - a.size.height)))];
  else if (modo == 3) { [CATransaction begin]; [CATransaction setDisableActions:YES]; troca.contents = (__bridge id)par[n & 1]; [CATransaction commit]; }
  else if (modo == 1) [w setFrame:NSMakeRect(a.origin.x, a.origin.y, round(a.size.width + k * (b.size.width - a.size.width)), round(a.size.height + k * (b.size.height - a.size.height))) display:YES]; } @end
static void esp(double s) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]]; }
int main(int c, char **v) { @autoreleasepool { lk = [NSLock new]; BOOL texto = !strcmp(v[1], "texto"); int modo = !strcmp(v[2], "mover") ? 0 : !strcmp(v[2], "mudar") ? 1 : !strcmp(v[2], "trocar") ? 3 : 2; double seg = atof(v[3]); const double tam = getenv("TAM") ? atof(getenv("TAM")) : .55; const BOOL semSombra = getenv("SOMBRA") && getenv("SOMBRA")[0] == '0', fundo = getenv("FUNDO") != NULL, liso = getenv("BORDA") && getenv("BORDA")[0] == '0';
  id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) d = x; id q = [d newCommandQueue];
  Method mm = class_getInstanceMethod(object_getClass([q commandBuffer]), @selector(commit)); ocommit = method_setImplementation(mm, (IMP)mc);
  if (getenv("LOGS")) { Method m2 = class_getInstanceMethod(object_getClass(d), @selector(newTextureWithDescriptor:iosurface:plane:)); olog = method_setImplementation(m2, (IMP)mlog); }
  NSApplication *app = NSApplication.sharedApplication; app.activationPolicy = NSApplicationActivationPolicyRegular; [app finishLaunching];
  NSRect vf = NSScreen.mainScreen.visibleFrame, f0 = NSMakeRect(vf.origin.x, vf.origin.y, round(vf.size.width * tam), round(vf.size.height * tam * 1.09));
  NSWindow *bk = nil; if (fundo) { bk = [[NSWindow alloc] initWithContentRect:vf styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO]; bk.releasedWhenClosed = NO; bk.hasShadow = NO; bk.opaque = YES; bk.backgroundColor = NSColor.darkGrayColor; bk.contentView = [Liso new]; [bk orderFrontRegardless]; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect:f0 styleMask:liso ? NSWindowStyleMaskBorderless : NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO]; w.releasedWhenClosed = NO; w.title = @"Teste de GPU (fecha sozinho)";
  if (texto) { NSTextView *t = [[NSTextView alloc] initWithFrame:w.contentLayoutRect]; t.string = [@"" stringByPaddingToLength:9000 withString:@"Texto de teste para a janela do G15. " startingAtIndex:0]; t.autoresizingMask = 18; w.contentView = t; } else w.contentView = [Liso new];
  const char *cor = getenv("COR"); if (cor) w.colorSpace = !strcmp(cor, "tela") ? NSScreen.mainScreen.colorSpace : !strcmp(cor, "p3") ? NSColorSpace.displayP3ColorSpace : NSColorSpace.sRGBColorSpace; if (getenv("TRANSP")) { w.opaque = NO; }
  if (getenv("PRIVADA")) w.sharingType = NSWindowSharingNone; if (getenv("NIVEL")) w.level = atoi(getenv("NIVEL"));
  if (semSombra) w.hasShadow = NO; [w setFrame:f0 display:YES]; [w makeKeyAndOrderFront:nil]; [app activateIgnoringOtherApps:YES]; esp(1.2);
  if (modo == 3) { NSView *cv = w.contentView; cv.wantsLayer = YES; troca = [CALayer layer]; troca.frame = cv.bounds; troca.opaque = YES; for (int i = 0; i < 2; i++) par[i] = sf(cv.bounds.size.width * 2, cv.bounds.size.height * 2, i ? 0xff606060 : 0xff707070); troca.contents = (__bridge id)par[0]; [cv.layer addSublayer:troca]; esp(.5); }
  if (getenv("CAMADAS")) { NSView *cv = w.contentView; cv.wantsLayer = YES; const int K = atoi(getenv("CAMADAS")); for (int i = 0; i < K; i++) { CALayer *y = [CALayer layer]; y.frame = cv.bounds; y.autoresizingMask = 18; y.backgroundColor = [NSColor colorWithRed:i * .09 green:.5 blue:1 - i * .09 alpha:.5].CGColor; [cv.layer addSublayer:y]; } esp(.5); }
  double bg0 = busy(), tb = CACurrentMediaTime(); esp(2.0); const double fundo_ = (busy() - bg0) / (CACurrentMediaTime() - tb);
  gW = w; P *p = [P new]; p->w = w; p->a = f0; p->b = vf; p->modo = modo; p->l = [w displayLinkWithTarget:p selector:@selector(passo:)]; [p->l addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; esp(1.0);
  [lk lock]; gT = gN = gMax = 0; [lk unlock]; int n0 = p->n; double b0 = busy(), c0 = cpu(), t0 = CACurrentMediaTime(); long long f = sc("debug.xeaccel_iop_ok"), lt = sc("debug.xeaccel_iop_xe_tile_ok");
  const double e0 = ebn("calls "), m0 = sc("debug.xeaccel_surface_gpu_marks"), bi0 = ebn("binds ");
  __block double fs = 0; __block int fn = 0; __block volatile BOOL on = YES; [NSThread detachNewThreadWithBlock:^{ while (on) { double a_ = act(); if (a_ > 0) { fs += a_; fn++; } usleep(20000); } }];
  esp(seg); on = NO; const double e1 = ebn("calls "), m1 = sc("debug.xeaccel_surface_gpu_marks"), bi1 = ebn("binds ");
  double dt = CACurrentMediaTime() - t0, b1 = busy(); int n1 = p->n; long long f1 = sc("debug.xeaccel_iop_ok"), lt1 = sc("debug.xeaccel_iop_xe_tile_ok"); double c1 = cpu(); [lk lock]; double g = gT * 1e3; int gn = gN; double gm = gMax * 1e3; [lk unlock];
  const double e2 = w.backingScaleFactor * w.backingScaleFactor, mp = modo == 1 ? 0 : w.frame.size.width * w.frame.size.height * e2 / 1e6;
  [p->l invalidate]; [w close]; [bk close]; double s = n1 - n0, qd = f1 - f, tot = b1 - b0;
  printf("[antes %3.0f ms/s] tam %.2f sombra %d borda %d fundo %d | %-5s %-6s %4.1f s | passos/s %5.1f quadros/s %5.1f (blocos %lld) | GPU total %6.1f ms/s = %5.2f ms/quadro | app: %5.2f ms/quadro em %.1f envios, maior %.2f | resto (WindowServer) %5.2f ms/quadro | CPU app %.2f ms/passo | %.0f MHz | %.2f Mpx: %.2f ns/px da janela | envios do sistema/quadro %.1f, marcas %.1f, ligacoes %.1f | cor %s\n", fundo_, tam, !semSombra, !liso, fundo, v[1], v[2], dt, s / dt, qd / dt, lt1 - lt, tot / dt, tot / qd, g / qd, gn / qd, gm, (tot - g) / qd, (c1 - c0) / s, fs / MAX(fn, 1), mp, (tot - g) / qd / mp, (e1 - e0) / qd, (m1 - m0) / qd, (bi1 - bi0) / qd, w.colorSpace.localizedName.UTF8String); esp(.3); } return 0; }
