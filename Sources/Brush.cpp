// Puts the steps of a sketch (Paint.swift) into pixels. Core Graphics mixes up
// colors when several threads fill at once, even with contexts of their own.
// Coverage, text and pictures are safe. So it only says how far shapes cover
// a pixel, and the colors are laid down here, with the rounding it uses.
// The system headers have a type called Style too.
#define Style SystemStyle
#include <CoreGraphics/CoreGraphics.h>
#undef Style
#include "Bridge.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
using namespace std;
namespace {
typedef uint8_t Bytes __attribute__((ext_vector_type(16)));
typedef uint16_t Wide __attribute__((ext_vector_type(16)));
inline Wide wide(Bytes x){return __builtin_convertvector(x,Wide);}
inline Bytes thin(Wide x){return __builtin_convertvector(x,Bytes);}
inline Bytes load(const uint8_t *p){Bytes x;memcpy(&x,p,16);return x;}
inline void store(uint8_t *p,Bytes x){memcpy(p,&x,16);}
// x/255, to the nearest and rounded down.
inline Wide near255(Wide x){x+=128;return (x+(x>>8))>>8;}
inline Wide down255(Wide x){return (x+1+(x>>8))>>8;}
inline int near255(int x){x+=128;return (x+(x>>8))>>8;}

inline Cut meet(Cut a,Cut b){return {max(a.x0,b.x0),max(a.y0,b.y0),min(a.x1,b.x1),min(a.y1,b.y1)};}
inline bool empty(Cut a){return a.x0>=a.x1||a.y0>=a.y1;}
// How much of pixel i lies between two edges, both in 1/256 of a pixel.
inline int cover(int a,int b,int i){int c=min(b,(i+1)*256)-max(a,i*256);return c>=256?255:max(0,c-1);}

struct Dye {
 Bytes color;
 int alpha;
 Dye(unsigned int c){uint32_t four[4]={c,c,c,c};memcpy(&color,four,16);alpha=c>>24;}
};
struct Page {
 const Sheet &s;
 uint8_t *at(int x,int y)const{return s.pixels+size_t(y)*s.stride+x*4;}
 // n pixels that all have the same coverage m.
 void run(int x,int y,int n,int m,const Dye &c)const{
   if(n<=0||m<=0)return;
   uint8_t *d=at(x,y);
   if(m==255&&c.alpha==255){uint32_t p;memcpy(&p,&c.color,4);memset_pattern4(d,&p,size_t(n)*4);return;}
   Wide s=wide(c.color),add,keep;
   bool solid=c.alpha==255;
   if(solid){add=s*uint16_t(m);keep=uint16_t(255-m);}
   else{Wide sm=near255(s*uint16_t(m));add=sm;keep=uint16_t(255-near255(c.alpha*m));}
   auto four=[&](Bytes old){return thin(solid?down255(add+wide(old)*keep):add+near255(wide(old)*keep));};
   for(;n>=4;n-=4,d+=16)store(d,four(load(d)));
   if(n>0){uint8_t t[16]={};memcpy(t,d,n*4);Bytes r=four(load(t));memcpy(d,&r,n*4);}
 }
 // n pixels with a coverage each.
 void row(int x,int y,int n,const uint8_t *m,const Dye &c)const{
   uint8_t *d=at(x,y);
   Wide s=wide(c.color);
   bool solid=c.alpha==255;
   auto four=[&](Bytes old,uint32_t cover){
     Bytes q;uint32_t v[4]={cover&255,cover>>8&255,cover>>16&255,cover>>24};
     for(int i=0;i<4;i++)v[i]*=0x01010101u;
     memcpy(&q,v,16);
     Wide k=wide(q);
     if(solid)return thin(down255(s*k+wide(old)*(255-k)));
     return thin(near255(s*k)+near255(wide(old)*(255-near255(uint16_t(c.alpha)*k))));
   };
   for(;n>=4;n-=4,d+=16,m+=4){uint32_t v;memcpy(&v,m,4);if(v)store(d,four(load(d),v));}
   if(n>0){uint32_t v=0;memcpy(&v,m,n);if(v){uint8_t t[16]={};memcpy(t,d,n*4);Bytes r=four(load(t),v);memcpy(d,&r,n*4);}}
 }
 // A rectangle. The edges are in 1/256 of a pixel.
 void box(Cut cut,Cut e,const Dye &c)const{
   Cut p=meet(cut,{e.x0>>8,e.y0>>8,(e.x1+255)>>8,(e.y1+255)>>8});
   if(empty(p))return;
   int left=e.x0>>8,right=(e.x1-1)>>8,ml=cover(e.x0,e.x1,left),mr=right>left?cover(e.x0,e.x1,right):0;
   for(int y=p.y0;y<p.y1;y++){
     int m=cover(e.y0,e.y1,y);
     if(!m)continue;
     int a=p.x0,b=p.x1;
     if(a==left&&ml<255){run(a,y,1,ml*m/255,c);a++;}
     if(right>left&&b==right+1&&mr<255&&b>a){run(right,y,1,mr*m/255,c);b--;}
     run(a,y,b-a,m,c);
   }
 }
 // A mask from Core Graphics. One column and one row of it repeat to fill the size.
 void shape(Cut cut,const Step &q,const Dye &c)const{
   Cut p=meet(cut,q.area);
   const uint8_t *mask=(const uint8_t*)q.data;
   int w=q.area.x1-q.area.x0,h=q.area.y1-q.area.y0,wide=w-q.w,high=h-q.h;
   for(int y=p.y0;y<p.y1;y++){
     int j=y-q.area.y0;
     if(j>q.midY)j=max(q.midY,j-high);
     const uint8_t *m=mask+size_t(j)*q.w;
     int x=p.x0-q.area.x0,end=p.x1-q.area.x0;
     if(wide==0){row(p.x0,y,end-x,m+x,c);continue;}
     if(x<q.midX){int n=min(end,q.midX)-x;row(q.area.x0+x,y,n,m+x,c);x+=n;}
     int stop=min(end,q.midX+wide+1);
     if(x<stop){run(q.area.x0+x,y,stop-x,m[q.midX],c);x=stop;}
     if(x<end)row(q.area.x0+x,y,end-x,m+x-wide,c);
   }
 }
 // Finished pixels, laid over what is there.
 void decal(Cut cut,const Step &q)const{
   Cut p=meet(cut,q.area);
   for(int y=p.y0;y<p.y1;y++){
     const uint8_t *s=(const uint8_t*)q.data+(size_t(y-q.area.y0)*q.w+(p.x0-q.area.x0))*4;
     uint8_t *d=at(p.x0,y);
     for(int n=(p.x1-p.x0)*4,i=0;i<n;i+=4){int k=255-s[i+3];for(int j=0;j<4;j++)d[i+j]=uint8_t(s[i+j]+near255(d[i+j]*k));}
   }
 }
};
// A small bitmap that holds only coverage.
struct Scratch {
 vector<uint8_t> bytes;
 CGContextRef ctx=nullptr;
 int w=0,h=0;
 void size(int a,int b){
   if(a<=w&&b<=h){memset(bytes.data(),0,size_t(w)*h);return;}
   if(ctx)CGContextRelease(ctx);
   w=max(a,w);h=max(b,h);bytes.assign(size_t(w)*h,0);
   ctx=CGBitmapContextCreate(bytes.data(),w,h,8,w,nullptr,kCGImageAlphaOnly);
 }
 ~Scratch(){if(ctx)CGContextRelease(ctx);}
};
struct Painter {
 Page page;
 Cut job;
 CGContextRef ctx=nullptr;
 Scratch scratch;
 CGContextRef context(){
   if(!ctx){
     const Sheet &s=page.s;
     ctx=CGBitmapContextCreate(s.pixels,s.width,s.height,8,s.stride,(CGColorSpaceRef)s.space,kCGImageAlphaPremultipliedFirst|kCGBitmapByteOrder32Little);
     CGContextClipToRect(ctx,CGRectMake(job.x0,s.height-job.y1,job.x1-job.x0,job.y1-job.y0));
   }
   return ctx;
 }
 // The pixels a clip covers wholly. The ones it cuts through are done apart.
 static Cut inside(const Cut &e){return {(e.x0+255)>>8,(e.y0+255)>>8,e.x1>>8,e.y1>>8};}
 // Along a soft clip edge a pixel takes the shape's coverage times the clip's.
 template<class F>void rim(const Cut &clip,Cut area,const Dye &c,F cover2){
   Cut in=inside(clip),p=meet(meet(job,area),{clip.x0>>8,clip.y0>>8,(clip.x1+255)>>8,(clip.y1+255)>>8});
   for(int y=p.y0;y<p.y1;y++)for(int x=p.x0;x<p.x1;x++){
     if(x>=in.x0&&x<in.x1&&y>=in.y0&&y<in.y1){x=in.x1-1;continue;}
     int k=cover(clip.x0,clip.x1,x)*cover(clip.y0,clip.y1,y)/255;
     page.run(x,y,1,cover2(x,y)*k/255,c);
   }
 }
 void box(const Cut &clip,bool soft,Cut e,const Dye &c){
   page.box(meet(job,inside(clip)),e,c);
   if(soft)rim(clip,{e.x0>>8,e.y0>>8,(e.x1+255)>>8,(e.y1+255)>>8},c,[&](int x,int y){return cover(e.x0,e.x1,x)*cover(e.y0,e.y1,y)/255;});
 }
 void shape(const Cut &clip,bool soft,const Step &q,const Dye &c){
   page.shape(meet(job,inside(clip)),q,c);
   if(!soft)return;
   int wide=q.area.x1-q.area.x0-q.w,high=q.area.y1-q.area.y0-q.h;
   rim(clip,q.area,c,[&](int x,int y){
     int i=x-q.area.x0,j=y-q.area.y0;
     if(i>q.midX)i=max(q.midX,i-wide);
     if(j>q.midY)j=max(q.midY,j-high);
     return int(((const uint8_t*)q.data)[size_t(j)*q.w+i]);
   });
 }
 void picture(const Step &q,const Crop &clip){
   CGContextRef g=context();
   CGContextSaveGState(g);
   CGContextConcatCTM(g,CGAffineTransformMake(q.sx,0,0,-q.sy,q.tx,page.s.height-q.ty));
   if(clip.cuts)CGContextClipToRect(g,CGRectMake(clip.x,clip.y,clip.w,clip.h));
   CGContextTranslateCTM(g,q.x,q.y+q.high);CGContextScaleCTM(g,1,-1);
   CGContextSetInterpolationQuality(g,(CGInterpolationQuality)q.w);
   if(q.h)CGContextSetBlendMode(g,kCGBlendModeCopy);
   CGContextDrawImage(g,CGRectMake(0,0,q.wide,q.high),(CGImageRef)q.data);
   CGContextRestoreGState(g);
 }
 // Every note of a lane that shows, in the order of the list.
 void notes(const Step &q,const Crop &clip){
   const NoteRow &n=*(const NoteRow*)q.data;
   Cut part=meet(job,q.area);
   if(empty(part))return;
   // The beats this job can show, with room for the least width of a note.
   double pad=(n.least+2)/n.scale,x0=(part.x0-q.tx)/q.sx,x1=(part.x1-q.tx)/q.sx;
   double from=max(n.from,n.start+(x0-n.dx)/n.scale-pad),to=min(n.to,n.start+(x1-n.dx)/n.scale+pad);
   for(int b=0,first=0;first<n.count;b++,first+=64){
     if(n.first[b]>=n.to||n.last[b]<=n.from||n.first[b]>to||n.last[b]<from)continue;
     for(int i=first;i<min(n.count,first+64);i++){
       double t=n.begin[i],e=n.end[i];
       if(!(t<n.to&&e>n.from)||t>to||e<from)continue;
       double x=(t-n.start)*n.scale+n.dx,w=max(n.least,n.length[i]*n.scale-n.gap);
       double y=n.middle+double(n.sum-2*n.pitch[i])*n.unit/2-n.rise;
       double left=q.sx*x+q.tx,right=q.sx*(x+w)+q.tx,top=q.sy*y+q.ty,foot=q.sy*(y+n.high)+q.ty;
       if(foot<part.y0||top>part.y1||right<part.x0||left>part.x1)continue;
       Dye c(n.marked&&n.marked[i]?n.mark:n.dyes?n.dyes[n.shade[i]]:n.dye);
       if(min(w,n.high)<2.2||n.corner==0){
         box(clip.edge,clip.soft,edges(left,top,right,foot),c);
         continue;
       }
       Step m=q;
       m.area={int(floor(left)),int(floor(top)),int(ceil(right)),int(ceil(foot))};
       int wide=m.area.x1-m.area.x0,high=m.area.y1-m.area.y0,reach=int(ceil(n.corner*q.sx))+3,cut=max(0,wide-2*reach-2);
       m.w=wide-cut;m.h=high;m.midX=cut?reach:0;m.midY=0;
       scratch.size(m.w,high);
       m.w=scratch.w;
       // The bitmap can be wider than the note. Only the columns in use count.
       CGContextSaveGState(scratch.ctx);
       CGContextConcatCTM(scratch.ctx,CGAffineTransformMake(q.sx,0,0,-q.sy,q.tx-m.area.x0,scratch.h-(q.ty-m.area.y0)));
       double corner=min(n.corner,min(w*.5,n.high*.5)),less=cut/q.sx;
       CGPathRef path=CGPathCreateWithRoundedRect(CGRectMake(x,y,w-less,n.high),corner,corner,nullptr);
       CGContextAddPath(scratch.ctx,path);CGContextFillPath(scratch.ctx);CGPathRelease(path);
       CGContextRestoreGState(scratch.ctx);
       note(clip,m,cut,c);
     }
   }
 }
 void note(const Crop &clip,const Step &m,int cut,const Dye &c){
   Cut in=meet(meet(job,inside(clip.edge)),m.area);
   auto column=[&](int x){int i=x-m.area.x0;return cut&&i>m.midX?max(m.midX,i-cut):i;};
   for(int y=in.y0;y<in.y1;y++){
     const uint8_t *r=scratch.bytes.data()+size_t(y-m.area.y0)*m.w;
     int x=in.x0;
     while(x<in.x1){
       if(cut&&x-m.area.x0>=m.midX&&x-m.area.x0<=m.midX+cut){int stop=min(in.x1,m.area.x0+m.midX+cut+1);page.run(x,y,stop-x,r[m.midX],c);x=stop;}
       else{page.run(x,y,1,r[column(x)],c);x++;}
     }
   }
   if(clip.soft)rim(clip.edge,m.area,c,[&](int x,int y){return int(scratch.bytes[size_t(y-m.area.y0)*m.w+column(x)]);});
 }
 ~Painter(){if(ctx)CGContextRelease(ctx);}
};
}
// Core Graphics rounds edges to 1/256 of a pixel, halves up from the bottom left.
Cut edges(double left,double top,double right,double bottom){
 return {int(floor(left*256+.5)),int(ceil(top*256-.5)),int(floor(right*256+.5)),int(ceil(bottom*256-.5))};
}
void brush(const Sheet *sheet,const Step *steps,int first,int count,const Crop *crops,Cut job){
 Painter p{{*sheet},job};
 for(int i=first;i<count;i++){
   const Step &q=steps[i];
   if(empty(meet(job,q.area)))continue;
   const Crop &clip=crops[q.crop];
   switch(q.kind){
     case stepBox:p.box(clip.edge,clip.soft,q.box,Dye(q.dye));break;
     case stepShape:p.shape(clip.edge,clip.soft,q,Dye(q.dye));break;
     case stepDecal:p.page.decal(meet(job,Painter::inside(clip.edge)),q);break;
     case stepPicture:p.picture(q,clip);break;
     case stepNotes:p.notes(q,clip);break;
   }
 }
}
