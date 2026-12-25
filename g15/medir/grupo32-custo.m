// Quanto custa compilar para 32 threads os shaders que usam operacoes de simdgroup (issue 19): tempo de GPU, menor de N vezes, e soma do resultado.
// Argumentos: N e quais partes (n, i, g). Rodar duas vezes, com NVMTL_SIMD32=0 e =1 (NVMTL_PROCESS_ENV=1), alternando. Os "controle" nao usam simd: nao podem mudar.
//   clang -fobjc-arc -O1 -framework Metal -framework Foundation -framework MetalPerformanceShaders -framework MetalPerformanceShadersGraph ... [N]
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <MetalPerformanceShadersGraph/MetalPerformanceShadersGraph.h>
#include <stdio.h>
#include <math.h>
static NSString *src=@"#include <metal_stdlib>\nusing namespace metal;\n"
"#define P device const float*a[[buffer(0)]],device float*o[[buffer(1)]],uint g[[thread_position_in_grid]],uint t[[thread_index_in_threadgroup]],uint w[[threadgroup_position_in_grid]],uint l[[thread_index_in_simdgroup]],uint s[[simdgroup_index_in_threadgroup]],uint n[[simdgroups_per_threadgroup]]\n"
"kernel void controle_soma(P){ float v=0; for(uint i=0;i<16;i++) v+=a[(g*16+i)&0x3fffff]; o[g]=v; }\n"
"kernel void controle_conta(P){ float v=a[g]; for(uint i=0;i<48;i++) v=fma(v,0.99f,sin(v)*0.01f); o[g]=v; }\n"
"kernel void reduz(P,threadgroup float*q[[threadgroup(0)]]){ float v=0; for(uint i=0;i<16;i++) v+=a[(g*16+i)&0x3fffff]; v=simd_sum(v); if(l==0) q[s]=v; threadgroup_barrier(mem_flags::mem_threadgroup); if(t==0){ float r=0; for(uint i=0;i<n;i++) r+=q[i]; o[w]=r; } }\n"
"kernel void maximo(P){ float v=a[g]; for(uint i=1;i<16;i++) v=max(v,a[(g*16+i)&0x3fffff]); o[g]=simd_max(v)-simd_min(v); }\n"
"kernel void prefixo(P){ float v=a[g]; v=simd_prefix_inclusive_sum(v); v+=simd_prefix_exclusive_sum(v*0.5f); o[g]=v; }\n"
"kernel void primeiro(P){ float v=a[g]; if(simd_any(v>10.0f)) for(uint i=0;i<8;i++) v+=a[(g+i*64)&0x3fffff]; if(simd_is_first()) v*=2; o[g]=v; }\n"
"kernel void conta_simd(P){ float v=a[g]; for(uint i=0;i<48;i++) v=fma(v,0.99f,sin(v)*0.01f); o[g]=v+simd_sum(v)*1e-3f; }\n"
"kernel void muitos_regs(P){ float r[24]; for(uint i=0;i<24;i++) r[i]=a[(g*24+i)&0x3fffff]; for(uint k=0;k<6;k++) for(uint i=0;i<24;i++) r[i]=fma(r[(i*7+5)%24],r[(i+k)%24]*0.1f,r[i]*0.5f); float v=0; for(uint i=0;i<24;i++) v+=r[i]; o[g]=v+simd_sum(v)*1e-3f; }\n"
"kernel void matriz(P){ simdgroup_float8x8 x,y,z=make_filled_simdgroup_matrix<float,8,8>(0.0f); uint b=(w*n+s)*64; for(uint i=0;i<16;i++){ simdgroup_load(x,a+((b+i*64)&0x3fffc0),8); simdgroup_load(y,a+((b*3+i*128)&0x3fffc0),8); simdgroup_multiply_accumulate(z,x,y,z); } simdgroup_store(z,o+(b&0xfffc0),8); }\n";
static double soma(const float*f,size_t n){ double s=0; for(size_t i=0;i<n;i++) s+=isfinite(f[i])?f[i]:1e9; return s; }
int main(int c,char**v){@autoreleasepool{ setvbuf(stdout,NULL,_IOLBF,0); int N=c>1?atoi(v[1]):25; const char*qual=c>2?v[2]:"nig"; /* n: nucleos nossos, i: imagem e matriz da MPS, g: MPSGraph */ id<MTLDevice> d=nil; for(id<MTLDevice> x in MTLCopyAllDevices()) if([x.name containsString:@"Intel"]) d=x; if(!d) return 1;
 NSError*e=nil; id<MTLLibrary> lib=[d newLibraryWithSource:src options:nil error:&e]; if(!lib){puts(e.description.UTF8String);return 1;}
 id<MTLCommandQueue> q=[d newCommandQueue]; const size_t M=1<<22; id<MTLBuffer> a=[d newBufferWithLength:M*4 options:0],o=[d newBufferWithLength:M*4 options:0]; float*A=a.contents; for(size_t i=0;i<M;i++) A[i]=(float)((i*2654435761u>>20)%997)/64;
 double (^corre)(void(^)(id<MTLCommandBuffer>))=^(void(^f)(id<MTLCommandBuffer>)){ double m=1e9; for(int i=0;i<N;i++) @autoreleasepool{ id<MTLCommandBuffer> cb=[q commandBuffer]; f(cb); [cb commit]; [cb waitUntilCompleted]; if(cb.status!=MTLCommandBufferStatusCompleted) return -1.0; m=fmin(m,(cb.GPUEndTime-cb.GPUStartTime)*1e3); } return m; };
 corre(^(id<MTLCommandBuffer> cb){ id<MTLBlitCommandEncoder> b=[cb blitCommandEncoder]; for(int i=0;i<4;i++)[b fillBuffer:o range:NSMakeRange(0,M*4) value:0]; [b endEncoding]; });
 if(strchr(qual,'n')) for(NSString*n in @[@"controle_soma",@"controle_conta",@"reduz",@"maximo",@"prefixo",@"primeiro",@"conta_simd",@"muitos_regs",@"matriz"]) for(int tg=64;tg<=256;tg*=4){ id<MTLComputePipelineState> p=[d newComputePipelineStateWithFunction:[lib newFunctionWithName:n] error:&e]; if(!p){printf("%-16s NAO COMPILA\n",n.UTF8String);continue;}
  memset(o.contents,0,M*4); double ms=corre(^(id<MTLCommandBuffer> cb){ id<MTLComputeCommandEncoder> k=[cb computeCommandEncoder]; [k setComputePipelineState:p]; [k setBuffer:a offset:0 atIndex:0]; [k setBuffer:o offset:0 atIndex:1]; [k setThreadgroupMemoryLength:1024 atIndex:0]; [k dispatchThreads:MTLSizeMake(1<<20,1,1) threadsPerThreadgroup:MTLSizeMake(tg,1,1)]; [k endEncoding]; });
  printf("%-16s tg %3d  %8.3f ms  soma %.6g\n",n.UTF8String,tg,ms,soma(o.contents,M)); }
 // MPS de verdade
 if(strchr(qual,'i')){
 MTLTextureDescriptor*td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:1920 height:1080 mipmapped:NO]; td.usage=MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite; td.storageMode=MTLStorageModeManaged; id<MTLTexture> t0=[d newTextureWithDescriptor:td],t1=[d newTextureWithDescriptor:td];
 uint8_t*px=malloc(1920*1080*4); for(size_t i=0;i<1920*1080*4;i++) px[i]=(uint8_t)(i*2654435761u>>22); [t0 replaceRegion:MTLRegionMake2D(0,0,1920,1080) mipmapLevel:0 withBytes:px bytesPerRow:7680];
 MPSImageGaussianBlur*bl=[[MPSImageGaussianBlur alloc] initWithDevice:d sigma:8]; MPSImageLanczosScale*ls=[[MPSImageLanczosScale alloc] initWithDevice:d]; MPSImageMedian*md=[[MPSImageMedian alloc] initWithDevice:d kernelDiameter:5];
 printf("%-16s         %8.3f ms\n","MPS borrao",corre(^(id<MTLCommandBuffer> cb){[bl encodeToCommandBuffer:cb sourceTexture:t0 destinationTexture:t1];}));
 printf("%-16s         %8.3f ms\n","MPS lanczos",corre(^(id<MTLCommandBuffer> cb){[ls encodeToCommandBuffer:cb sourceTexture:t0 destinationTexture:t1];}));
 printf("%-16s         %8.3f ms\n","MPS mediana",corre(^(id<MTLCommandBuffer> cb){[md encodeToCommandBuffer:cb sourceTexture:t0 destinationTexture:t1];}));
 { MPSMatrixDescriptor*mm=[MPSMatrixDescriptor matrixDescriptorWithRows:512 columns:512 rowBytes:2048 dataType:MPSDataTypeFloat32]; MPSMatrix*x=[[MPSMatrix alloc] initWithBuffer:a descriptor:mm],*z=[[MPSMatrix alloc] initWithBuffer:o descriptor:mm]; MPSMatrixMultiplication*mu=[[MPSMatrixMultiplication alloc] initWithDevice:d resultRows:512 resultColumns:512 interiorColumns:512];
   double ms=corre(^(id<MTLCommandBuffer> cb){[mu encodeToCommandBuffer:cb leftMatrix:x rightMatrix:x resultMatrix:z];}); printf("%-16s         %8.3f ms  soma %.6g\n","MPS matriz 512",ms,soma(o.contents,512*512)); }
 }
 if(strchr(qual,'g')){ MPSGraph*g=[MPSGraph new]; NSArray*sh=@[@1,@128,@128,@32],*ws=@[@3,@3,@32,@64]; MPSGraphTensor*x=[g placeholderWithShape:sh dataType:MPSDataTypeFloat32 name:nil],*w=[g placeholderWithShape:ws dataType:MPSDataTypeFloat32 name:nil];
   MPSGraphConvolution2DOpDescriptor*cd=[MPSGraphConvolution2DOpDescriptor descriptorWithStrideInX:1 strideInY:1 dilationRateInX:1 dilationRateInY:1 groups:1 paddingStyle:MPSGraphPaddingStyleTF_SAME dataLayout:MPSGraphTensorNamedDataLayoutNHWC weightsLayout:MPSGraphTensorNamedDataLayoutHWIO];
   MPSGraphTensor*y=[g convolution2DWithSourceTensor:x weightsTensor:w descriptor:cd name:nil]; y=[g reLUWithTensor:y name:nil]; MPSGraphTensor*r=[g softMaxWithTensor:[g reshapeTensor:y withShape:@[@16384,@64] name:nil] axis:1 name:nil]; MPSGraphTensor*m=[g matrixMultiplicationWithPrimaryTensor:[g transposeTensor:r dimension:0 withDimension:1 name:nil] secondaryTensor:r name:nil];
   MPSGraphTensorData*xd=[[MPSGraphTensorData alloc] initWithMTLBuffer:a shape:sh dataType:MPSDataTypeFloat32],*wd=[[MPSGraphTensorData alloc] initWithMTLBuffer:a shape:ws dataType:MPSDataTypeFloat32]; double best=1e9,s1=0,s2=0;
   for(int i=0;i<N;i++) @autoreleasepool{ uint64_t t=clock_gettime_nsec_np(CLOCK_UPTIME_RAW); NSDictionary*res=[g runWithMTLCommandQueue:q feeds:@{x:xd,w:wd} targetTensors:@[y,m] targetOperations:nil]; best=fmin(best,(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)-t)/1e6); static float yb[128*128*64],mb[4096]; [[res[y] mpsndarray] readBytes:yb strideBytes:nil]; [[res[m] mpsndarray] readBytes:mb strideBytes:nil]; s1=soma(yb,128*128*64); s2=soma(mb,4096); }
   printf("%-16s         %8.3f ms  conv %.7g  softmax+matmul %.7g\n","MPSGraph",best,s1,s2); } }}
