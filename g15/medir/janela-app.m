// O que um app paga por desenhar a janela dele: direto na IOSurface (linear), pelo desvio (NVMTL_LINEAR_SHADOW=1) ou numa imagem so da GPU,
// que e o jeito do driver da Apple (toda IOSurface vira blocos numa memoria a parte). Por quadro: limpa + CAMADAS retangulos com mistura; depois
// um segundo envio le a janela, como o WindowServer. Nao abre janela.  out/janela-app [quadros]   (NVMTL_PROCESS_ENV=1 [NVMTL_LINEAR_SHADOW=1])
//   clang -O2 -fobjc-arc -framework Metal -framework Foundation -framework IOSurface g15/medir/janela-app.m -o out/janela-app
#import <Metal/Metal.h>
#import <IOSurface/IOSurface.h>
static int cmp(const void *a, const void *b) { double x = *(double *)a, y = *(double *)b; return x < y ? -1 : x > y; }
int main(int c, char **v) { @autoreleasepool { int N = c > 1 ? atoi(v[1]) : 40; const char *cg = getenv("CARGA"); const BOOL carga = cg && cg[0] == '1';   // CARGA=1: nao limpa, desenha por cima do que ja havia (atualizacao parcial)
  id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) d = x; if (!d) return 1;
  id<MTLCommandQueue> q = [d newCommandQueue], q2 = [d newCommandQueue]; NSError *e = nil;
  id<MTLLibrary> l = [d newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal; struct V { float4 p [[position]]; float2 t; };"
    "vertex V v(uint i [[vertex_id]], constant float4 &r [[buffer(0)]]) { float2 k = float2(i & 1, i >> 1); V o; o.p = float4(r.xy + k * r.zw, 0, 1); o.t = k; return o; }"
    "fragment half4 f(V v [[stage_in]], constant float4 &r [[buffer(0)]]) { return half4(half(v.t.x) * .4h, half(v.t.y) * .3h, half(r.x) * .1h + .2h, .5h); }"
    "fragment half4 g(V v [[stage_in]], texture2d<half> t [[texture(0)]]) { constexpr sampler s(filter::linear); return t.sample(s, v.t); }" options:nil error:&e]; if (!l) { NSLog(@"%@", e); return 1; }
  id<MTLRenderPipelineState> (^mk)(NSString *, BOOL) = ^(NSString *f, BOOL m) { MTLRenderPipelineDescriptor *p = [MTLRenderPipelineDescriptor new]; p.vertexFunction = [l newFunctionWithName:@"v"]; p.fragmentFunction = [l newFunctionWithName:f];
    MTLRenderPipelineColorAttachmentDescriptor *a = p.colorAttachments[0]; a.pixelFormat = 80; a.blendingEnabled = m; a.destinationRGBBlendFactor = a.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    NSError *er = nil; return [d newRenderPipelineStateWithDescriptor:p error:&er]; };
  id<MTLRenderPipelineState> pf = mk(@"f", YES), pg = mk(@"g", NO); int tam[2][2] = { { 1920, 1080 }, { 3840, 2160 } }, cam[3] = { 1, 3, 6 }; const int nc = getenv("SO3") ? 1 : 3; if (nc == 1) { cam[0] = atoi(getenv("SO3")); if (cam[0] < 2) cam[0] = 3; if (getenv("SO3")[0] == '0') cam[0] = 1; }
  const int area = getenv("AREA") ? atoi(getenv("AREA")) : 100;   // AREA=25: so um quarto da janela muda; SO3=n: so n camadas (0 = uma)
  for (int s = 0; s < 2; s++) { int W = tam[s][0], H = tam[s][1]; MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:80 width:W height:H mipmapped:NO]; td.usage = 5; td.storageMode = MTLStorageModePrivate;
    id<MTLTexture> tela = [d newTextureWithDescriptor:td], t[2][3]; size_t bpr = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, W * 4);
    for (int i = 0; i < 3; i++) { td.storageMode = MTLStorageModePrivate; t[1][i] = [d newTextureWithDescriptor:td]; td.storageMode = MTLStorageModeManaged;
      IOSurfaceRef o = IOSurfaceCreate((__bridge CFDictionaryRef)@{(id)kIOSurfaceWidth:@(W), (id)kIOSurfaceHeight:@(H), (id)kIOSurfaceBytesPerElement:@4, (id)kIOSurfaceBytesPerRow:@(bpr), (id)kIOSurfacePixelFormat:@((int)'BGRA')}); t[0][i] = [d newTextureWithDescriptor:td iosurface:o plane:0]; }
    for (int k = 0; k < nc; k++) for (int m = 0; m < 2; m++) { double *A = calloc(N, 8), *B = calloc(N, 8);
      for (int f = -8; f < N; f++) @autoreleasepool { id<MTLTexture> al = t[m][(f + 8) % 3]; MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor renderPassDescriptor]; r.colorAttachments[0].texture = al; r.colorAttachments[0].loadAction = carga ? MTLLoadActionLoad : MTLLoadActionClear;
        id<MTLCommandBuffer> cb = [q commandBuffer]; id<MTLRenderCommandEncoder> en = [cb renderCommandEncoderWithDescriptor:r]; [en setRenderPipelineState:pf]; if (area < 100) [en setScissorRect:(MTLScissorRect){ 40, 60, W / 2, H * area / 50 > H - 60 ? H - 60 : H * area / 50 }];
        for (int j = 0; j < cam[k]; j++) { float b[4] = { -1 + j * .01f, -1, 2 - j * .01f, 2 }; [en setVertexBytes:b length:16 atIndex:0]; [en setFragmentBytes:b length:16 atIndex:0]; [en drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4]; }
        [en endEncoding]; [cb commit]; r.colorAttachments[0].texture = tela; r.colorAttachments[0].loadAction = MTLLoadActionDontCare; id<MTLCommandBuffer> cc = [q2 commandBuffer]; en = [cc renderCommandEncoderWithDescriptor:r]; [en setRenderPipelineState:pg]; float b[4] = { -1, -1, 2, 2 };
        [en setVertexBytes:b length:16 atIndex:0]; [en setFragmentTexture:al atIndex:0]; [en drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4]; [en endEncoding]; [cb waitUntilCompleted]; [cc commit]; [cc waitUntilCompleted];
        if (f >= 0) { A[f] = (cb.GPUEndTime - cb.GPUStartTime) * 1e3; B[f] = (cc.GPUEndTime - cc.GPUStartTime) * 1e3; } }
      qsort(A, N, 8, cmp); qsort(B, N, 8, cmp); printf("%dx%d %d camadas %s: app %.2f ms, leitura %.2f ms, soma %.2f\n", W, H, cam[k], m ? "so-gpu " : "janela ", A[N / 2], B[N / 2], A[N / 2] + B[N / 2]); free(A); free(B); } }
} return 0; }
