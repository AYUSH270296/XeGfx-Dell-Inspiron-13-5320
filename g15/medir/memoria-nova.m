// Quanto custa a GPU receber memoria nova de uma vez? Cada volta cria N texturas do tamanho pedido, limpa todas num envio so, espera e solta.
// Mede o tempo do primeiro envio (a memoria nasce nele) e o de um segundo envio igual, com a memoria ja pronta. Entre as voltas, uma pausa para a reserva encher.
//   clang -fobjc-arc -O2 -framework Metal -framework Foundation g15/medir/memoria-nova.m -o out/memoria-nova
//   out/memoria-nova [texturas=3] [largura=3840] [altura=2160] [voltas=8] [pausa em ms=300]
#import <Metal/Metal.h>
#include <time.h>
static double ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e6; }
static int cmp(const void *a, const void *b) { double x = *(double *)a, y = *(double *)b; return x < y ? -1 : x > y; }
int main(int c, char **v) { @autoreleasepool {
  int n = c > 1 ? atoi(v[1]) : 3, w = c > 2 ? atoi(v[2]) : 3840, h = c > 3 ? atoi(v[3]) : 2160, voltas = c > 4 ? atoi(v[4]) : 8, pausa = c > 5 ? atoi(v[5]) : 300;
  id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if (x.lowPower || [x.name containsString:@"Intel"]) d = x;
  if (!d) return puts("sem GPU da Intel"), 1;
  id<MTLCommandQueue> q = [d newCommandQueue]; MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:w height:h mipmapped:NO];
  t.storageMode = MTLStorageModePrivate; t.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
  if (voltas > 200) voltas = 200; double a[200], b[200];
  for (int r = -1; r < voltas; r++) { @autoreleasepool {   // a volta -1 aquece
    NSMutableArray *ts = [NSMutableArray new]; for (int i = 0; i < n; i++) [ts addObject:[d newTextureWithDescriptor:t]];
    for (int k = 0; k < 2; k++) {
      id<MTLCommandBuffer> m = [q commandBuffer];
      for (id<MTLTexture> x in ts) { MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor new]; p.colorAttachments[0].texture = x; p.colorAttachments[0].loadAction = MTLLoadActionClear; p.colorAttachments[0].storeAction = MTLStoreActionStore; [[m renderCommandEncoderWithDescriptor:p] endEncoding]; }
      const double t0 = ms(); [m commit]; [m waitUntilCompleted]; if (r >= 0) (k ? b : a)[r] = ms() - t0; if (m.error) return printf("erro %s\n", m.error.description.UTF8String), 1; } }
    usleep(pausa * 1000); }
  qsort(a, voltas, 8, cmp); qsort(b, voltas, 8, cmp);
  printf("%d x %dx%d (%d MB): memoria nova %.1f ms (%.1f-%.1f), pronta %.1f ms\n", n, w, h, (int)((long)n * w * h * 4 >> 20), a[voltas / 2], a[0], a[voltas - 1], b[voltas / 2]); } }
