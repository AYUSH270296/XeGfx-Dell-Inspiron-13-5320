// Matrizes 8x8 de simdgroup em meia precisao (issue 19): produto, soma acumulada e o caso misto (meias, soma em float), contra a CPU.
// Valores pequenos e inteiros: o resultado certo e exato em half. Tambem as operacoes simd_* comuns, que dependem da largura 32.
//   clang -fobjc-arc -O1 -framework Metal -framework Foundation g15/medir/grupo32-meio.m -o out/grupo32-meio
#import <Metal/Metal.h>
#include <stdio.h>
static NSString *src=@"#include <metal_stdlib>\nusing namespace metal;\n"
"#define A device const half*a[[buffer(0)]],device const half*b[[buffer(1)]],device half*c[[buffer(2)]],device float*f[[buffer(3)]]\n"
"kernel void mult(A){ simdgroup_half8x8 x,y,z; simdgroup_load(x,a,8); simdgroup_load(y,b,8); simdgroup_multiply(z,x,y); simdgroup_store(z,c,8); }\n"
"kernel void oper(A){ simdgroup_half8x8 x,y; simdgroup_load(x,a,8); simdgroup_load(y,b,8); simdgroup_store(x*y,c,8); }\n"
"kernel void acum(A){ simdgroup_half8x8 x,y,z=make_filled_simdgroup_matrix<half,8,8>(1.0h); simdgroup_load(x,a,8); simdgroup_load(y,b,8); for(int i=0;i<3;i++) simdgroup_multiply_accumulate(z,x,y,z); simdgroup_store(z,c,8); }\n"
"kernel void misto(A){ simdgroup_half8x8 x,y; simdgroup_float8x8 z=make_filled_simdgroup_matrix<float,8,8>(0.5f); simdgroup_load(x,a,8); simdgroup_load(y,b,8); simdgroup_multiply_accumulate(z,x,y,z); simdgroup_store(z,f,8); }\n"
"kernel void largo(device uint*u[[buffer(0)]],uint t[[thread_position_in_threadgroup]],uint l[[thread_index_in_simdgroup]],uint g[[simdgroup_index_in_threadgroup]],uint n[[threads_per_simdgroup]],uint q[[simdgroups_per_threadgroup]]){\n"
" device uint*o=u+t*8; o[0]=l; o[1]=g; o[2]=n; o[3]=q; o[4]=simd_sum(t); o[5]=simd_prefix_exclusive_sum(1u); o[6]=simd_shuffle(t,31u-l); o[7]=simd_max(t); }\n";
int main(void){@autoreleasepool{ int ruins=0; for(id<MTLDevice> d in MTLCopyAllDevices()){ if(![d.name containsString:@"Intel"])continue; NSError*e=nil;
 id<MTLLibrary> l=[d newLibraryWithSource:src options:nil error:&e]; if(!l){printf("lib: %s\n",e.description.UTF8String);return 1;}
 id<MTLCommandQueue> q=[d newCommandQueue];
 for(NSString*n in @[@"mult",@"oper",@"acum",@"misto",@"largo"]){ e=nil; id<MTLComputePipelineState> p=[d newComputePipelineStateWithFunction:[l newFunctionWithName:n] error:&e];
  if(!p){printf("%-6s NAO COMPILA: %s\n",n.UTF8String,e.localizedDescription.UTF8String);ruins++;continue;}
  for(int tg=32;tg<=128;tg*=2){ id<MTLBuffer> a=[d newBufferWithLength:8192 options:0],b=[d newBufferWithLength:256 options:0],c=[d newBufferWithLength:256 options:0],f=[d newBufferWithLength:256 options:0]; __fp16*A=a.contents,*B=b.contents,*C=c.contents; float*F=f.contents; BOOL s=[n isEqual:@"largo"];
   if(!s) for(int i=0;i<64;i++){A[i]=(i*i*7+i)%5;B[i]=(i*i*3+5*i)%7;C[i]=-1;F[i]=-1;}
   id<MTLCommandBuffer> cb=[q commandBuffer]; id<MTLComputeCommandEncoder> en=[cb computeCommandEncoder]; [en setComputePipelineState:p]; [en setBuffer:a offset:0 atIndex:0];[en setBuffer:b offset:0 atIndex:1];[en setBuffer:c offset:0 atIndex:2];[en setBuffer:f offset:0 atIndex:3];
   [en dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(tg,1,1)];[en endEncoding];[cb commit];[cb waitUntilCompleted];
   int er=0,de=64;
   if(s){ de=tg; const uint32_t*u=a.contents; for(uint32_t t=0;t<(uint32_t)tg;t++){ const uint32_t*o=u+t*8,g=t/32,l=t%32,b0=g*32; er+=o[0]!=l||o[1]!=g||o[2]!=32||o[3]!=(uint32_t)tg/32||o[4]!=32*b0+496||o[5]!=l||o[6]!=b0+31-l||o[7]!=b0+31; } }
   else for(int r=0;r<8;r++)for(int k=0;k<8;k++){ float v=0; for(int j=0;j<8;j++)v+=(float)A[r*8+j]*(float)B[j*8+k]; if([n isEqual:@"acum"])v=1+3*v; if([n isEqual:@"misto"])v+=0.5f; er+=([n isEqual:@"misto"]?F[r*8+k]:(float)C[r*8+k])!=v; }
   printf("%-6s grupo %3d: %d de %d errados%s\n",n.UTF8String,tg,er,de,cb.status==MTLCommandBufferStatusCompleted?"":" (COMANDO FALHOU)"); ruins+=er!=0||cb.status!=MTLCommandBufferStatusCompleted; } } }
 printf("%s: %d caso(s) ruim(ns)\n",ruins?"FALHOU":"OK",ruins); return ruins!=0; }}
