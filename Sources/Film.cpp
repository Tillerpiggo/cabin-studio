// Finishing passes for the CPU stage: glow and spin. Both work on BGRA bytes
// in place of CoreGraphics' general image resampler, in bands on all cores.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include <dispatch/dispatch.h>
#include "Bridge.h"
using namespace std;
// Exports already render one frame per core. Splitting those again only adds
// contention, so a worker can ask for its bands to run in place.
thread_local bool solo=false;
void renderSolo(bool on){solo=on;}
bool renderingSolo(void){return solo;}
// A failed GPU pass leaves its part of the picture empty. Remember that per
// thread, so an export can draw the frame again instead of saving it.
thread_local bool failed=false;
void drawn(bool ok){if(!ok)failed=true;}
bool drawFailed(void){bool f=failed;failed=false;return f;}
void eachBand(int count,void (^body)(size_t)){
 if(solo){for(int i=0;i<count;i++)body(i);}
 else dispatch_apply(count,DISPATCH_APPLY_AUTO,body);
}
namespace {
constexpr int bands=16;
typedef uint16_t u16x4 __attribute__((ext_vector_type(4)));
typedef uint32_t u32x4 __attribute__((ext_vector_type(4)));
typedef uint8_t u8x4 __attribute__((ext_vector_type(4)));
inline u32x4 load(const unsigned char *p){u8x4 v;memcpy(&v,p,4);return __builtin_convertvector(v,u32x4);}
}
// Average 4x4 blocks into a quarter-size image.
void shrink4(const unsigned char *src,int stride,int n,unsigned char *dst,int dstStride){
 const int m=n/4;
 eachBand(bands,^(size_t b){
   for(int y=int(m*b/bands);y<int(m*(b+1)/bands);y++){
     const unsigned char *in=src+size_t(4*y)*stride;unsigned char *out=dst+size_t(y)*dstStride;
     for(int x=0;x<m;x++)for(int c=0;c<4;c++){
       int v=8;
       for(int j=0;j<4;j++){const unsigned char *q=in+j*stride+16*x+c;v+=q[0]+q[4]+q[8]+q[12];}
       out[4*x+c]=v>>4;
     }
   }
 });
}
// Add a bilinearly enlarged quarter-size image, saturating like plusLighter.
void addGlow4(unsigned char *dst,int stride,int n,const unsigned char *small,int smallStride,double amount){
 const int m=n/4,gain=int(lround(amount*1024));
 eachBand(bands,^(size_t b){
   vector<uint16_t> row(4*(m+2));
   vector<uint8_t> add(4*(4*m+8));
   for(int y=int(n*b/bands);y<int(n*(b+1)/bands);y++){
     // Pixel centers fall 1/8, 3/8, 5/8 and 7/8 of the way between samples.
     const int pos=2*y-3,cell=pos>>3,w=pos&7;
     const unsigned char *p=small+size_t(clamp(cell,0,m-1))*smallStride,*q=small+size_t(clamp(cell+1,0,m-1))*smallStride;
     uint16_t *r=row.data()+4;
     for(int i=0;i<4*m;i++)r[i]=uint16_t(p[i]*(8-w)+q[i]*w);
     for(int c=0;c<4;c++){r[c-4]=r[c];r[4*m+c]=r[4*(m-1)+c];}
     uint8_t *a=add.data();
     for(int k=-1;k<m;k++){
       const uint16_t *s=r+4*k;uint8_t *o=a+16*(k+1);
       for(int f=0;f<4;f++)for(int c=0;c<4;c++)
         o[4*f+c]=uint8_t(((uint32_t(s[c])*(7-2*f)+uint32_t(s[c+4])*(2*f+1))*gain+32768)>>16);
     }
     // The first two enlarged pixels lie outside the image.
     unsigned char *d=dst+size_t(y)*stride;const uint8_t *o=a+8;
     for(int i=0;i<4*n;i++){int v=d[i]+o[i];d[i]=v>255?255:v;}
   }
 });
}
// Rotate about the center, enlarged so that no corner is exposed.
void spinStage(const unsigned char *src,int stride,unsigned char *dst,int dstStride,int n,double angle,double zoom){
 const double c=cos(angle)/zoom,s=sin(angle)/zoom,half=n*.5;
 eachBand(bands,^(size_t b){
   const int64_t one=1<<16,limit=int64_t(n-1)*one;
   const int64_t du=llround(c*one),dv=llround(s*one);
   for(int y=int(n*b/bands);y<int(n*(b+1)/bands);y++){
     const double px=.5-half,py=y+.5-half;
     int64_t u=llround((px*c-py*s+half-.5)*one),v=llround((px*s+py*c+half-.5)*one);
     unsigned char *out=dst+size_t(y)*dstStride;
     for(int x=0;x<n;x++,u+=du,v+=dv){
       const int64_t a=clamp<int64_t>(u,0,limit),e=clamp<int64_t>(v,0,limit);
       const int ix=int(a>>16),iy=int(e>>16);
       const uint32_t fx=uint32_t(a>>8)&255,fy=uint32_t(e>>8)&255;
       const unsigned char *p=src+size_t(iy)*stride+4*ix,*q=iy+1<n?p+stride:p;
       const int step=ix+1<n?4:0;
       const u32x4 top=load(p)*(256-fx)+load(p+step)*fx,low=load(q)*(256-fx)+load(q+step)*fx;
       const u8x4 r=__builtin_convertvector((top*(256-fy)+low*fy+32768)>>16,u8x4);
       memcpy(out+4*x,&r,4);
     }
   }
 });
}
