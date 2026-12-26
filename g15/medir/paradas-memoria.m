// Quanto demora a GPU usar imagens novas: N texturas de LxA criadas, pintadas pela GPU, conferidas em um ponto e soltas, por volta. Mostra o tempo do
// envio ao fim, quantas voltas passaram de 16 ms e o que cada etapa do kernel gastou por pagina. Mede as paradas longas das issues 23 e 33.
//   clang -fobjc-arc -O2 -framework Foundation -framework Metal g15/medir/paradas-memoria.m -o out/paradas-memoria; out/paradas-memoria [voltas=40] [texturas=2] [L=3840] [A=2160] [pausa ms=100] [limite s=0]
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <mach/mach_time.h>
#include <pthread/qos.h>
#include <sys/sysctl.h>
static double ms(uint64_t a) { static mach_timebase_info_data_t t; if (!t.denom) mach_timebase_info(&t); return (double)a * t.numer / t.denom / 1e6; }
static NSString *ler(const char *n) { size_t l = 0; if (sysctlbyname(n, NULL, &l, NULL, 0)) return @""; l += 512; char *b = calloc(1, l + 1); sysctlbyname(n, b, &l, NULL, 0); NSString *s = @(b); free(b); return s; }
static NSDictionary<NSString *, NSArray<NSNumber *> *> *partes(NSString *s) { NSMutableDictionary *d = [NSMutableDictionary new];   // nome -> chamadas, us, paginas, lentas
	for (NSString *p in [s componentsSeparatedByString:@"|"]) { char n[64] = ""; long c = 0, u = 0, g = 0, l = 0; if (sscanf(p.UTF8String, " %63s calls %ld us %ld pages %ld slow %ld", n, &c, &u, &g, &l) == 5) d[@(n)] = @[@(c), @(u), @(g), @(l)];
		else if (sscanf(p.UTF8String, " %63s us %ld max %ld slow %ld", n, &u, &g, &l) == 4) d[@(n)] = @[@0, @(u), @0, @(l)]; } return d; }
static int cmp(const void *a, const void *b) { double x = *(double *)a, y = *(double *)b; return (x > y) - (x < y); }
int main(int ac, char **av) { @autoreleasepool { int a[6] = { 40, 2, 3840, 2160, 100, 0 }; for (int i = 1; i < ac && i < 7; i++) a[i - 1] = atoi(av[i]); int V = a[0]; const int N = a[1], W = a[2], H = a[3];
	pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
	id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) d = x; if (!d) return puts("sem UHD"), 1; id<MTLCommandQueue> q = [d newCommandQueue];
	MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:W height:H mipmapped:NO]; td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead; td.storageMode = MTLStorageModePrivate;
	id<MTLBuffer> r = [d newBufferWithLength:256 * N options:MTLResourceStorageModeShared]; double *t = calloc(V, sizeof *t), *k = calloc(V, sizeof *k); int errado = 0; NSDictionary *p0 = partes(ler("debug.xegfx_pages")), *e0 = partes(ler("debug.xegfx_eb"));
	const uint64_t ini = mach_absolute_time(); for (int v = 0; v < V; v++) @autoreleasepool { if (a[5] && v && ms(mach_absolute_time() - ini) > a[5] * 1e3) { V = v; break; } const uint64_t i = mach_absolute_time(); NSMutableArray *ts = [NSMutableArray new]; for (int n = 0; n < N; n++) [ts addObject:[d newTextureWithDescriptor:td]]; id<MTLCommandBuffer> c = [q commandBuffer]; const int cor = 1 + v % 250;
		for (id<MTLTexture> x in ts) { MTLRenderPassDescriptor *m = [MTLRenderPassDescriptor renderPassDescriptor]; m.colorAttachments[0].texture = x; m.colorAttachments[0].loadAction = MTLLoadActionClear; m.colorAttachments[0].storeAction = MTLStoreActionStore; m.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, cor / 255., 1); [[c renderCommandEncoderWithDescriptor:m] endEncoding]; }
		id<MTLBlitCommandEncoder> e = [c blitCommandEncoder]; for (int n = 0; n < N; n++) [e copyFromTexture:ts[n] sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(W - 1, H - 1, 0) sourceSize:MTLSizeMake(1, 1, 1) toBuffer:r destinationOffset:256 * n destinationBytesPerRow:256 destinationBytesPerImage:256]; [e endEncoding];
		const uint64_t j = mach_absolute_time(); [c commit]; k[v] = ms(mach_absolute_time() - j); [c waitUntilCompleted]; t[v] = ms(mach_absolute_time() - i); for (int n = 0; n < N; n++) errado += ((uint8_t *)r.contents)[256 * n] != cor; ts = nil; c = nil; usleep(a[4] * 1000); }
	usleep(200000); NSDictionary *p1 = partes(ler("debug.xegfx_pages")), *e1 = partes(ler("debug.xegfx_eb")); int lentos = 0; for (int v = 0; v < V; v++) lentos += t[v] > 16; qsort(t, V, sizeof *t, cmp); qsort(k, V, sizeof *k, cmp);
	printf("%d x %dx%d, pausa %d ms: mediana %.2f ms, p95 %.2f, pior %.2f, acima de 16 ms %d de %d, erradas %d | so o envio (CPU): mediana %.2f, p95 %.2f, pior %.2f\n ", N, W, H, a[4], t[V / 2], t[V * 95 / 100], t[V - 1], lentos, V, errado, k[V / 2], k[V * 95 / 100], k[V - 1]);
	for (NSString *k in @[@"vp_shmem", @"sg_pages", @"pool_take", @"pool_new", @"pool_zero", @"run_free", @"obj_free", @"up_hold"]) if (p1[k]) printf(" %s %.0f pag %.1f ms/volta;", k.UTF8String, [p1[k][2] doubleValue] - [p0[k][2] doubleValue], ([p1[k][1] doubleValue] - [p0[k][1] doubleValue]) / 1e3 / V);
	printf(" reloc %.1f ms/volta, lentos +%.0f\n", ([e1[@"reloc"][1] doubleValue] - [e0[@"reloc"][1] doubleValue]) / 1e3 / V, [e1[@"reloc"][3] doubleValue] - [e0[@"reloc"][3] doubleValue]); return errado != 0; } }
