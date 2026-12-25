// A imagem de uma janela que o app so ATUALIZA tem de sair igual com e sem o desvio (NVMTL_APP_TILED, plugin/xg_apptile.h). Sequencia sorteada e
// repetivel de envios sobre uma IOSurface: passadas que limpam ou mantem, recortes, camadas, leitura da propria janela, blit e calculo no meio, outra
// passada fora dela, leitura e escrita pela CPU entre envios. Imprime uma soma por tamanho; compare as linhas entre os modos.
//   clang -O2 -fobjc-arc -framework Metal -framework Foundation -framework IOSurface g15/medir/janela-parcial.m -o out/janela-parcial
//   NVMTL_PROCESS_ENV=1 NVMTL_APP_TILED=0|1|2 out/janela-parcial [envios] [semente]
#import <Metal/Metal.h>
#import <IOSurface/IOSurface.h>
#include <dlfcn.h>
static uint64_t rs; static unsigned rnd(unsigned n) { rs = rs * 6364136223846793005ull + 1442695040888963407ull; return (unsigned)(rs >> 33) % n; }
static uint64_t soma(IOSurfaceRef s) { IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL); const uint8_t *b = IOSurfaceGetBaseAddress(s); const size_t r = IOSurfaceGetBytesPerRow(s), w = IOSurfaceGetWidth(s), h = IOSurfaceGetHeight(s);
  uint64_t v = 1469598103934665603ull; for (size_t y = 0; y < h; y++) { const uint32_t *p = (const uint32_t *)(b + y * r); for (size_t x = 0; x < w; x++) v = (v ^ p[x]) * 1099511628211ull; } IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL); return v; }
int main(int ac, char **av) { @autoreleasepool { const int n = ac > 1 ? atoi(av[1]) : 60; const char *pl = getenv("PLUGIN"); if (pl && !dlopen(pl, RTLD_NOW | RTLD_GLOBAL)) { puts(dlerror()); return 1; }
  id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) d = x; if (!d) return 1; id<MTLCommandQueue> q = [d newCommandQueue]; NSError *e = nil;
  id<MTLLibrary> l = [d newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal; struct V { float4 p [[position]]; float2 t; };"
    "vertex V v(uint i [[vertex_id]], constant float4 &r [[buffer(0)]]) { float2 c = float2(i & 1, i >> 1); V o; o.p = float4(r.xy + c * r.zw, 0, 1); o.t = c; return o; }"
    "fragment float4 f(V i [[stage_in]], constant float4 &c [[buffer(0)]]) { return float4(c.rgb * (0.5 + 0.5 * i.t.x) * c.a, c.a); }"
    "fragment float4 g(V i [[stage_in]], texture2d<float> t [[texture(0)]]) { return t.read(uint2(i.p.xy)) * float4(0.5, 0.75, 1, 1); }"
    "kernel void k(texture2d<float, access::read> a [[texture(0)]], device float4 *o [[buffer(0)]], uint2 p [[thread_position_in_grid]]) { o[p.y * 64 + p.x] = a.read(p * 4); }" options:nil error:&e]; if (!l) { NSLog(@"%@", e); return 1; }
  id<MTLRenderPipelineState> ps[2]; for (int i = 0; i < 2; i++) { MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new]; pd.vertexFunction = [l newFunctionWithName:@"v"]; pd.fragmentFunction = [l newFunctionWithName:i ? @"g" : @"f"];
    MTLRenderPipelineColorAttachmentDescriptor *c = pd.colorAttachments[0]; c.pixelFormat = MTLPixelFormatBGRA8Unorm; c.blendingEnabled = YES; c.sourceRGBBlendFactor = MTLBlendFactorOne; c.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    c.sourceAlphaBlendFactor = MTLBlendFactorOne; c.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha; ps[i] = [d newRenderPipelineStateWithDescriptor:pd error:&e]; }
  id<MTLComputePipelineState> cp = [d newComputePipelineStateWithFunction:[l newFunctionWithName:@"k"] error:&e]; id<MTLBuffer> bo = [d newBufferWithLength:64 * 64 * 16 options:MTLResourceStorageModeShared];
  static const int T[][2] = { { 640, 400 }, { 1366, 768 }, { 1920, 1080 }, { 2561, 1441 } };
  for (int t = 0; t < 4; t++) { const int W = T[t][0], H = T[t][1]; rs = 77 + t + (ac > 2 ? atoi(av[2]) * 1000 : 0);
    IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef)@{ (id)kIOSurfaceWidth: @(W), (id)kIOSurfaceHeight: @(H), (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfacePixelFormat: @((unsigned)'BGRA') });
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:W height:H mipmapped:NO]; td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead; td.storageMode = MTLStorageModeShared;
    id<MTLTexture> jan = [d newTextureWithDescriptor:td iosurface:s plane:0]; td.storageMode = MTLStorageModePrivate; id<MTLTexture> fora = [d newTextureWithDescriptor:td]; id<MTLBuffer> bb = [d newBufferWithLength:(size_t)W * H * 4 options:MTLResourceStorageModeShared];
    uint64_t all = 0; int erros = 0; unsigned feito[8] = {0};
    for (int i = 0; i < n; i++) { @autoreleasepool { id<MTLCommandBuffer> cb = [q commandBuffer]; const int np = 1 + rnd(4);
      for (int p = 0; p < np; p++) { const unsigned o = i < 2 ? 0 : rnd(12);
        if (o == 9) { id<MTLBlitCommandEncoder> b = [cb blitCommandEncoder]; if (rnd(2)) [b copyFromTexture:jan sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(W, H, 1) toBuffer:bb destinationOffset:0 destinationBytesPerRow:W * 4 destinationBytesPerImage:(size_t)W * H * 4];
          else { const unsigned x = rnd(W / 2), y = rnd(H / 2); [b copyFromTexture:fora sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(W / 3, H / 3, 1) toTexture:jan destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(x, y, 0)]; } [b endEncoding]; feito[1]++; continue; }
        if (o == 10) { id<MTLComputeCommandEncoder> c = [cb computeCommandEncoder]; [c setComputePipelineState:cp]; [c setTexture:jan atIndex:0]; [c setBuffer:bo offset:0 atIndex:0]; [c dispatchThreads:MTLSizeMake(64, 64, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)]; [c endEncoding]; feito[2]++; continue; }
        const BOOL fo = o == 11 || (i < 2 && p == 0); MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor]; rp.colorAttachments[0].texture = fo ? fora : jan; rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        rp.colorAttachments[0].loadAction = i < 2 || !rnd(6) ? MTLLoadActionClear : MTLLoadActionLoad; rp.colorAttachments[0].clearColor = MTLClearColorMake(rnd(256) / 255., rnd(256) / 255., rnd(256) / 255., 1); feito[fo ? 3 : rp.colorAttachments[0].loadAction == MTLLoadActionLoad ? 4 : 5]++;
        id<MTLRenderCommandEncoder> r = [cb renderCommandEncoderWithDescriptor:rp]; const int nd = rnd(5); const BOOL cheia = !rnd(3);
        for (int k = 0; k < nd; k++) { const unsigned x = cheia ? 0 : rnd(W - 40), y = cheia ? 0 : rnd(H - 40), w = cheia ? W : 1 + rnd(W - x), h = cheia ? H : 1 + rnd(H - y); [r setScissorRect:(MTLScissorRect){ x, y, w, h }];
          const float rc[4] = { -1, -1, 2, 2 }, co[4] = { rnd(256) / 255.f, rnd(256) / 255.f, rnd(256) / 255.f, rnd(2) ? 1 : rnd(256) / 255.f }; const BOOL le = !rnd(4);   // le a outra: na passada da janela a de fora, na de fora a janela
          [r setRenderPipelineState:ps[le]]; [r setVertexBytes:rc length:16 atIndex:0]; if (le) [r setFragmentTexture:fo ? jan : fora atIndex:0]; else [r setFragmentBytes:co length:16 atIndex:0]; [r drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4]; }
        [r endEncoding]; }
      [cb commit]; [cb waitUntilCompleted]; if (cb.status != MTLCommandBufferStatusCompleted) erros++;
      all = (all ^ soma(s)) * 1099511628211ull; { const uint32_t *b = bb.contents; for (size_t x = 0; x < (size_t)W * H; x += 97) all = (all ^ b[x]) * 1099511628211ull; } { const uint32_t *b = bo.contents; for (int x = 0; x < 64 * 64 * 4; x++) all = (all ^ b[x]) * 1099511628211ull; }
      if (!rnd(5)) { IOSurfaceLock(s, 0, NULL); uint32_t *b = IOSurfaceGetBaseAddress(s); const size_t r = IOSurfaceGetBytesPerRow(s) / 4; const unsigned y0 = rnd(H - 20), v = rnd(1 << 24) | 0xff000000u; for (int y = 0; y < 20; y++) for (int x = 0; x < W; x++) b[(y0 + y) * r + x] = v; IOSurfaceUnlock(s, 0, NULL); feito[6]++; } } }
    printf("%dx%d: %016llx | erros %d | manteve %u, limpou %u, fora %u, blit %u, calculo %u, CPU %u\n", W, H, (unsigned long long)all, erros, feito[4], feito[5], feito[3], feito[1], feito[2], feito[6]); fflush(stdout); }
} return 0; }
