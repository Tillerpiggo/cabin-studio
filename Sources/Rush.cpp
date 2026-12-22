#include <algorithm>
#include <cmath>
#include <cstdio>
#include <vector>
#include <cstdlib>
using namespace std;
#include "Bridge.h"
// The original Rush rasterizer, with per-thread storage for offline rendering.
thread_local int N=0;
constexpr float pi=3.14159265f;
struct V{float x,y,z;};
V operator+(V a,V b){return {a.x+b.x,a.y+b.y,a.z+b.z};}
V operator*(V a,float s){return {a.x*s,a.y*s,a.z*s};}
thread_local V colors[3];
struct P {float x,y,z; V col;};
struct Pixel{float depth;V c;};
thread_local vector<Pixel> img,bg;
thread_local vector<unsigned int> backdrop;
float sat(float x){return min(1.f,max(0.f,x));}
// Geometry is collected first, then rasterized in horizontal bands on all
// cores. Each band keeps submission order, so depth ties resolve as before.
struct Tri {P a,b,c;};
thread_local vector<Tri> mesh;
inline void tri(const P &a,const P &b,const P &c){mesh.push_back({a,b,c});}
static void fill(P a,P b,P c,int from,int to,int N,Pixel *img){
 if(a.y>b.y)swap(a,b);if(b.y>c.y)swap(b,c);if(a.y>b.y)swap(a,b);
 int y0=max(from,int(ceilf(a.y))),y1=min(to,int(ceilf(c.y)));
 if(y0>=y1)return;
 auto lerp=[](P a,P b,float k){return P{a.x+(b.x-a.x)*k,0,a.z+(b.z-a.z)*k,a.col*(1-k)+b.col*k};};
 float dy=1/(c.y-a.y);
 for(int y=y0;y<y1;y++){
 P l=lerp(a,c,(y-a.y)*dy),r=y<b.y?lerp(a,b,(y-a.y)/(b.y-a.y)):lerp(b,c,(y-b.y)/(c.y-b.y));
 if(l.x>r.x)swap(l,r);
 int i=max(0,int(ceilf(l.x))),end=min(N,int(ceilf(r.x)));
 if(i>=end)continue;
 float s=1/(r.x-l.x);
 for(;i<end;i++){
 Pixel& px=img[y*N+i];float k=(i-l.x)*s,z=l.z+(r.z-l.z)*k;
 if(z>px.depth)px={z,l.col*(1-k)+r.col*k};
 }
 }
}

void arc(E e,float time,float fade,float gap,float punch){
 int r=e.r;
 float a=time-e.t,b=a-e.d;
 if(e.d<=0||b>.22f||a< -4)return;
 float first=max(0.f,(a-.22f)/e.d),last=min(1.f,(a+4)/e.d);
 float A=min(.875f,e.peak/432);
 const int L=9;
 P prev[L],next[L];
 int steps=ceilf((last-first)*(34+54*sat((a+5)/5)+32*e.d));
 if(steps<=0)return;
 for(int j=0;j<=steps;j++){
 float u=first+(last-first)*j/steps,age=a-u*e.d;
 float D=1-age,R=540/D;
 float h=sat((R-108.f)/432.f),m=1-h;
 float X=R+(gap-108.f)*m*m;
 float dX=1-2*(gap-108.f)*m/432.f;
 float k0=sat((R-108.f)/105);
 float env=sinf(k0*pi*.5f);
 float deriv=k0<1?cosf(k0*pi*.5f)*pi/210:0;
 
 float s=sinf(pi*u),y=A*s;
 float slope=((y-D*A*pi*cosf(pi*u)/e.d)*env+R*y*deriv)/dX;
 y*=env;
 float impact=punch;
 float rad=R*(r==0?.079f:r==1?.089f:.032f)*e.w*min(1.f,.32f+e.d*.52f)*sinf(1.570796f*sat(min(u,1-u)*4.7f))*(1+.22f*impact);
 float bend=A*D*D*pi*pi*s/(e.d*e.d*R*powf(1+slope*slope,1.5f));rad=min(rad,.76f/(.00001f+abs(bend)));float tip=sat((R-108.f)/38);
 rad=rad*tip+(1-tip)*e.w*(r==2?6:19)*sinf(tip*pi/2);
 float dx=rad/sqrtf(1+slope*slope);
 float fog=.55f+.45f*sat((R-108.f)/210)+.47f*(1-tip);
 float lum=fade*fog*(1+.17f*impact);
 for(int k=0;k<L;k++){
 float q=(k-4)*.25f,normal=sqrtf(1-q*q);
 float shade=.24f+.70f*normal-.17f*q;
 float spec=expf(-24*(q+.32f)*(q+.32f))*.32f+.14f*powf(abs(q),5);
 V col=colors[r]*(lum*shade)+V{240,249,255}*(lum*spec)+V{7,11,18}*(1-lum);
 next[k]={(N/540.f)*(X-q*slope*dx)-.5f,(N/540.f)*(R*y+q*dx)-.5f,R+rad*normal+(2-r)*.01f,col};
 if(j&&k){tri(prev[k-1],prev[k],next[k]);tri(prev[k-1],next[k],next[k-1]);}
 }
 copy(next,next+L,prev);
 }
}
void rush(unsigned char *pixels,int size,int stride,const E *events,int count,float t,const Style *style,bool score){
 if(N!=size){
   N=size; img.resize(N*N); bg.resize(N*N); backdrop.clear();
   for(int y=0;y<N;y++)for(int x=0;x<N;x++){
     float a=expf(-(x*x+y*y)/(290000.f*(N/1080.f)*(N/1080.f)));
     bg[y*N+x]={0,V{4,7,13}+V{12,21,32}*a};
   }
 }
 if(!count && !backdrop.empty()){
   for(int y=0;y<N;y++) copy_n(backdrop.data()+y*N,N,(unsigned int*)(pixels+y*stride));
   return;
 }
 mesh.clear();
 auto &surface=count ? img:bg;
 float clock[3]={t,t,t},gap[3]={},pulse[3]={};
 for(int i=0;i<3;i++)colors[i]={style[i].red,style[i].green,style[i].blue};
 for(int i=0;i<count;i++){
   auto e=events[i];
   if(e.r>=3||t<e.t||t>=e.t+e.d)continue;
   int r=e.r;
   float age=t-e.t,u=age/e.d,w=min(.21f,.097f*e.d);
   float drive=(r==2?1.65f:3.f)*(score?sat((514-t)/2):1)*style[r].drive;
   clock[r]+=drive*w*(expf((age-e.d)/w)-expf(-age/w)-(2*u-1)*(1-expf(-e.d/w)));
   gap[r]=(r==0?132:r==1?158:67)*min(1.f,sqrtf(e.d/1.7f))*(1-powf(abs(2*u-1),max(2.f,2.35f*e.d)))*style[r].gap;
   pulse[r]=expf(-min(age,e.d-age)*12);
 }
 for(int i=0;i<count;i++){
   auto e=events[i];
   if(e.r>=3){
     // A polyphonic MIDI note has its own clock. Reuse the tube mesh
     // and z buffer without changing any of the original three clocks.
     Style s=style[e.r];
     V prior=colors[0];
     colors[0]={s.red,s.green,s.blue};
     e.r=0;
     float age=t-e.t,u=sat(age/e.d),w=min(.21f,.097f*e.d);
     float pulse=0,gap=0,beat=t;
     if(age>=0&&age<e.d){
       beat+=3*s.drive*w*(expf((age-e.d)/w)-expf(-age/w)-(2*u-1)*(1-expf(-e.d/w)));
       gap=132*min(1.f,sqrtf(e.d/1.7f))*(1-powf(abs(2*u-1),max(2.f,2.35f*e.d)))*s.gap;
       pulse=expf(-min(age,e.d-age)*12);
     }
     arc(e,beat,1,gap,pulse);
     colors[0]=prior;
     continue;
   }
   arc(e,clock[e.r],score?sat((632.7f-t)/4)*(e.t>=514?.45f:1.f):1,gap[e.r],pulse[e.r]);
 }
 const int H=N/2,n=N,bands=16;
 Pixel *plane=surface.data();
 if(count){
   const Pixel *clean=bg.data();const Tri *list=mesh.data();const size_t total=mesh.size();
   eachBand(bands,^(size_t i){
     int from=int(n*i/bands),to=int(n*(i+1)/bands);
     copy(clean+from*n,clean+to*n,plane+from*n);
     for(size_t k=0;k<total;k++){
       const Tri &t=list[k];
       if(max(t.a.y,max(t.b.y,t.c.y))<=from-1||min(t.a.y,min(t.b.y,t.c.y))>=to)continue;
       fill(t.a,t.b,t.c,from,to,n,plane);
     }
   });
 }
 eachBand(bands,^(size_t band){
 for(int y=int(H*band/bands);y<int(H*(band+1)/bands);y++)for(int x=0;x<H;x++){
   V v={};
   for(int i=0;i<2;i++)for(int j=0;j<2;j++){
     const Pixel &p=plane[(2*y+i)*n+2*x+j],&q=plane[(2*x+j)*n+2*y+i]; v=v+(p.depth>q.depth?p:q).c;
   }
   unsigned int c=0xff000000u | (int(min(255.f,v.x*.25f))<<16) | (int(min(255.f,v.y*.25f))<<8) | int(min(255.f,v.z*.25f));
   for(int row:{H+y,H-1-y}){
     auto dst=(unsigned int*)(pixels+row*stride); dst[H+x]=dst[H-1-x]=c;
   }
 }
 });
 if(!count){
   backdrop.resize(N*N);
   for(int y=0;y<N;y++) copy_n((unsigned int*)(pixels+y*stride),N,backdrop.data()+y*N);
 }
}
