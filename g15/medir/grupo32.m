#import <Metal/Metal.h>
#include <stdio.h>
#include <string.h>
static NSString *src=@"#include <metal_stdlib>\nusing namespace metal;\n"
"#define A device const float*a[[buffer(0)]],device const float*b[[buffer(1)]],device float*c[[buffer(2)]],uint l[[thread_index_in_simdgroup]],uint sg[[simdgroup_index_in_threadgroup]]\n"
"kernel void copia(A){ simdgroup_float8x8 x; simdgroup_load(x,a,8); simdgroup_store(x,c,8); }\n"
"kernel void mult(A){ simdgroup_float8x8 x,y,z; simdgroup_load(x,a,8); simdgroup_load(y,b,8); simdgroup_multiply(z,x,y); simdgroup_store(z,c,8); }\n"
"kernel void oper(A){ simdgroup_float8x8 x,y; simdgroup_load(x,a,8); simdgroup_load(y,b,8); simdgroup_store(x*y,c,8); }\n"
"kernel void acum(A){ simdgroup_float8x8 x,y,z=make_filled_simdgroup_matrix<float,8,8>(0.0f); simdgroup_load(x,a,8); simdgroup_load(y,b,8); simdgroup_multiply_accumulate(z,x,y,z); simdgroup_store(z,c,8); }\n"
"kernel void ident(A){ simdgroup_float8x8 x,y(1.0f); simdgroup_load(x,a,8); simdgroup_store(x*y,c,8); }\n"
"kernel void largura(A){ c[l]=l; c[32]=simd_sum(1.0f); }\n";
int main(int ac,char**av){@autoreleasepool{ for(id<MTLDevice> d in MTLCopyAllDevices()){ if(![d.name containsString:@"Intel"])continue; NSError*e=nil;
 id<MTLLibrary> l=[d newLibraryWithSource:src options:nil error:&e]; if(!l){printf("lib: %s\n",e.description.UTF8String);return 1;}
 id<MTLCommandQueue> q=[d newCommandQueue];
 for(int tg=32;tg<=64;tg+=32) for(NSString*n in @[@"copia",@"ident",@"mult",@"oper",@"acum",@"largura"]){ e=nil; id<MTLComputePipelineState> p=[d newComputePipelineStateWithFunction:[l newFunctionWithName:n] error:&e]; if(!p){printf("%s FALHOU %s\n",n.UTF8String,e.localizedDescription.UTF8String);continue;}
  id<MTLBuffer> a=[d newBufferWithLength:256 options:0],b=[d newBufferWithLength:256 options:0],c=[d newBufferWithLength:256 options:0]; float*A=a.contents,*B=b.contents,*C=c.contents; for(int i=0;i<64;i++){A[i]=(i*i*7+i)%11;B[i]=(i*i*3+5*i)%13;C[i]=-1;}
  id<MTLCommandBuffer> cb=[q commandBuffer]; id<MTLComputeCommandEncoder> en=[cb computeCommandEncoder]; [en setComputePipelineState:p]; [en setBuffer:a offset:0 atIndex:0];[en setBuffer:b offset:0 atIndex:1];[en setBuffer:c offset:0 atIndex:2];
  [en dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(tg,1,1)];[en endEncoding];[cb commit];[cb waitUntilCompleted];
  int e1=0,e2=0,e3=0,e4=0,cp=0; for(int r=0;r<8;r++)for(int k=0;k<8;k++){ float s=0,t=0; for(int j=0;j<8;j++){s+=A[r*8+j]*B[j*8+k]; t+=B[r*8+j]*A[j*8+k];} float v=C[r*8+k],w=C[k*8+r]; e1+=v!=s;e2+=w!=s;e3+=v!=t;e4+=w!=t; cp+=v!=A[r*8+k]; }
  printf("grupo %d %-8s largura %lu | erros A*B %d, (A*B)t %d, B*A %d, (B*A)t %d, copia de A %d | %g %g %g %g ... %g %g ; [32]=%g\n",tg,n.UTF8String,(unsigned long)p.threadExecutionWidth,e1,e2,e3,e4,cp,C[0],C[1],C[2],C[3],C[8],C[63],C[32]);} 
 printf("esperado A*B: "); id x=nil;(void)x; }}}
