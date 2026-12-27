// espera-128 [segundos=4] [grupos=24]: o CoreAnimation, em GPU que nao e da Apple, para e espera a GPU a cada 128 trocas de alvo e envia a cada 64.
// O contador zera a cada quadro: so um quadro com 128 trocas ou mais espera.
// Desenha com o CARenderer uma cena com <grupos> alvos por quadro e conta essas esperas, quanto duram e o quadro inteiro; no fim, a soma da ultima imagem.
//   clang -fobjc-arc -O1 -framework Cocoa -framework Metal -framework QuartzCore g15/medir/espera-128.m -o out/espera-128
//   [PLUGIN=<binario> NVMTL_PROCESS_ENV=1 NVMTL_FINISH_SKIP=0|1] out/espera-128 4
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
static IMP oespera, ocommit, oag; static int nAg; static double tAg; static BOOL conta; static int nPer, nOut, nEnv; static double tPer, tOut; static unsigned char antes[96]; static BOOL tem;
static int divs(const unsigned char *p) { int n = 0; for (int i = 0; i + 3 < 96; i++) if (p[i] == 0x31 && p[i+1] == 0xd2 && p[i+2] == 0xf7 && (p[i+3] & 0xf8) == 0xf0) n++; return n; }
static void espera(id cb, SEL s) { const unsigned char *q = __builtin_return_address(1); Dl_info i = {0};
    const BOOL per = dladdr(q, &i) && i.dli_fname && strstr(i.dli_fname, "QuartzCore") && divs(q - 96) >= 2;
    if (per && !tem) { memcpy(antes, q - 96, 96); tem = YES; }
    const double a = CACurrentMediaTime(); ((void (*)(id, SEL))oespera)(cb, s); const double d = CACurrentMediaTime() - a;
    if (conta) { if (per) { nPer++; tPer += d; } else { nOut++; tOut += d; } } }
static void ag(id cb, SEL s) { const double a = CACurrentMediaTime(); ((void (*)(id, SEL))oag)(cb, s); if (conta) { nAg++; tAg += CACurrentMediaTime() - a; } }
static double tEnv, gpu; static int nGpu; static NSLock *lk;
static void commit(id cb, SEL s) { const BOOL x = conta; if (x) [cb addCompletedHandler:^(id<MTLCommandBuffer> b) { [lk lock]; gpu += b.GPUEndTime - b.GPUStartTime; nGpu++; [lk unlock]; }];
    const double a = CACurrentMediaTime(); ((void (*)(id, SEL))ocommit)(cb, s); if (x) { nEnv++; tEnv += CACurrentMediaTime() - a; } }
int main(int c, char **v) { @autoreleasepool {
    if (getenv("COMO")) setprogname(getenv("COMO"));   // COMO=WindowServer: o plugin segue as regras do compositor (com NVMTL_READER_WAITS=0, para nao avisar os apps)
    const char *plug = getenv("PLUGIN"); if (plug && !dlopen(plug, RTLD_NOW | RTLD_GLOBAL)) { puts(dlerror()); return 1; }
    const double seg = c > 1 ? atof(v[1]) : 4; const int G = c > 2 ? atoi(v[2]) : 24;
    id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) d = x; if (!d) return 1;
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1920 height:1080 mipmapped:NO]; td.usage = 5; td.storageMode = MTLStorageModeManaged;
    id<MTLTexture> tx[3]; for (int i = 0; i < 3; i++) tx[i] = [d newTextureWithDescriptor:td];
    id<MTLCommandQueue> q = [d newCommandQueue]; lk = [NSLock new]; Class k = object_getClass([q commandBuffer]);
    ocommit = method_setImplementation(class_getInstanceMethod(k, @selector(commit)), (IMP)commit);
    if (!getenv("LIVRE"))   // LIVRE=1: sem o medidor no meio, que esconde do plugin quem pediu a espera (NVMTL_FINISH_SKIP)
    oespera = method_setImplementation(class_getInstanceMethod(k, @selector(waitUntilCompleted)), (IMP)espera);
    oag = method_setImplementation(class_getInstanceMethod(k, @selector(waitUntilScheduled)), (IMP)ag);
    CARenderer *r = [CARenderer rendererWithMTLTexture:tx[0] options:@{kCARendererMetalCommandQueue: q}];
    CALayer *raiz = [CALayer layer]; raiz.frame = CGRectMake(0, 0, 1920, 1080); raiz.backgroundColor = NSColor.darkGrayColor.CGColor; NSMutableArray *gs = [NSMutableArray new];
    for (int i = 0; i < G; i++) { CALayer *g = [CALayer layer]; g.frame = G > 32 ? CGRectMake(10 + (i % 20) * 90, 10 + (i / 20) * 95, 400, 300) : CGRectMake(20 + (i % 8) * 230, 20 + (i / 8) * 260, 400, 300); g.opacity = 0.7; g.allowsGroupOpacity = YES; g.masksToBounds = NO;
        for (int j = 0; j < 4; j++) { CALayer *f = [CALayer layer]; f.frame = CGRectMake(j * 60, j * 40, 200, 150); f.cornerRadius = 14; f.backgroundColor = [NSColor colorWithHue:(i * 5 + j) % 17 / 17.0 saturation:0.8 brightness:0.9 alpha:0.8].CGColor; [g addSublayer:f]; }
        [raiz addSublayer:g]; [gs addObject:g]; }
    r.layer = raiz; r.bounds = raiz.bounds; [CATransaction flush]; int n = 0, fim = 0; double t0 = 0, pior = 0; NSMutableArray<NSNumber *> *T = [NSMutableArray new]; NSString *soma = @"";
    for (int f = 0; !fim; f++) { @autoreleasepool {
        if (f == 90) { conta = YES; t0 = CACurrentMediaTime(); }
        if (conta && CACurrentMediaTime() - t0 > seg) { fim = 1; conta = NO; }   // o ultimo quadro e sempre o mesmo: a soma compara as imagens
        const int p = fim ? 7 : f % 60; [CATransaction begin]; [CATransaction setDisableActions:YES]; for (CALayer *g in gs) g.transform = CATransform3DMakeTranslation(p, p / 2, 0); [CATransaction commit]; [CATransaction flush];
        const double a = CACurrentMediaTime(); id<MTLTexture> alvo = tx[f % 3]; [r setDestination:alvo]; [r beginFrameAtTime:a timeStamp:NULL]; [r addUpdateRect:raiz.bounds]; [r render]; [r endFrame];
        const double b = CACurrentMediaTime() - a; if (conta) { [T addObject:@(b * 1e3)]; pior = MAX(pior, b * 1e3); n++; }
        id<MTLCommandBuffer> cb = [q commandBuffer]; id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder]; [bl synchronizeResource:alvo]; [bl endEncoding]; [cb commit]; const BOOL x = conta; conta = NO; [cb waitUntilCompleted]; conta = x;
        if (fim) { NSMutableData *m = [NSMutableData dataWithLength:1920 * 1080 * 4]; [alvo getBytes:m.mutableBytes bytesPerRow:1920 * 4 fromRegion:MTLRegionMake2D(0, 0, 1920, 1080) mipmapLevel:0];
            unsigned char h[32]; CC_SHA256(m.bytes, (CC_LONG)m.length, h); soma = [NSString stringWithFormat:@"%02x%02x%02x%02x", h[0], h[1], h[2], h[3]]; } } }
    [T sortUsingSelector:@selector(compare:)];
    printf("%d quadros, %d alvos | espera a cada 128: %d vezes (1 a cada %.1f quadros), %.2f ms cada | outras esperas %d, %.2f ms | waitUntilScheduled %.1f por quadro, %.2f ms cada | %.1f envios por quadro, %.2f ms em cada commit, %.2f ms de GPU | desenhar: mediana %.2f, p95 %.2f, pior %.2f ms | imagem %s\n",
        n, G, nPer, nPer ? (double)n / nPer : 0, nPer ? tPer / nPer * 1e3 : 0, nOut, nOut ? tOut / nOut * 1e3 : 0, (double)nAg / n, nAg ? tAg / nAg * 1e3 : 0, (double)nEnv / n, nEnv ? tEnv / nEnv * 1e3 : 0, nGpu ? gpu / nGpu * 1e3 : 0, T[T.count / 2].doubleValue, T[T.count * 95 / 100].doubleValue, pior, soma.UTF8String);
    if (getenv("BYTES")) { for (int i = 0; i < 96; i++) printf("%02x", antes[i]); puts(tem ? "" : " (nenhuma)"); } } return 0; }
