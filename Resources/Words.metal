#include <metal_stdlib>
using namespace metal;

// Type for the Text instrument. A letter is its outline as short straight lines.
// Each pixel asks how far it is from the nearest one and whether it is inside,
// so edges are exact at any size and a letter can swell, stretch or turn.
struct Mark {
  // Rows of the map from the letter to the stage. The last column holds where
  // the bands of lines begin, how high each is, and the height of a capital.
  float4 a,b,c;
  float4 box;    // what it may cover, in its own plane
  float4 ink,edge;
  float4 form;   // weight, width of a line in pixels, blur, extra height
  float4 more;
  uint4 list;    // first band, whether one band has them all, kind
};
enum {flatInk,solidInk,ringInk,holeInk,pictureInk};

struct Corner {
  float4 at [[position]];
  float2 p;
  uint id [[flat]],band [[flat]],from [[flat]],count [[flat]];
};

// A stretched letter keeps its feet, its middle and its head as they are. Only
// what is between them grows, so its strokes keep their weight.
constant float2 zones=float2(0.17,0.41);
static float stretched(float y,float cap,float tall){
  if(tall<=0||y<=zones.x*cap)return y;
  float s=(zones.y-zones.x)*cap,g=tall*.5/s;
  return y+g*(clamp(y-zones.x*cap,0.,s)+clamp(y-(1-zones.y)*cap,0.,s));
}
// The way back, and how much of the letter one step up covers there.
static float2 unstretched(float y,float cap,float tall){
  float a=zones.x*cap,s=(zones.y-zones.x)*cap,big=s+tall*.5,mid=(1-2*zones.y)*cap,k=s/big;
  if(y<=a)return float2(y,1);
  y-=a;if(y<big)return float2(a+y*k,k);
  y-=big;if(y<mid)return float2(a+s+y,1);
  y-=mid;if(y<big)return float2(a+s+mid+y*k,k);
  return float2(a+2*s+mid+y-big,1);
}

vertex Corner wordCorner(uint v [[vertex_id]],uint i [[instance_id]],const device Mark *marks [[buffer(0)]],const device uint2 *bands [[buffer(1)]]){
  Corner out;
  uint id=i>>3,band=i&7;
  const device Mark &k=marks[id];
  float4 b=k.box;
  bool whole=k.list.y>0,gone=whole&&band>0;
  if(!whole){
    if(band>0)b.y=max(b.y,stretched(k.a.w+k.b.w*float(band),k.c.w,k.form.w));
    if(band<7)b.w=min(b.w,stretched(k.a.w+k.b.w*float(band+1),k.c.w,k.form.w));
    gone=b.w<=b.y;
  }
  out.id=id;out.band=band;out.from=0;out.count=0;out.p=0;out.at=float4(2,2,0,1);
  if(gone)return out;
  if(k.list.z!=pictureInk){uint2 l=bands[k.list.x+(whole?0:band)];out.from=l.x;out.count=l.y;}
  // A hole goes all over the stage. Its corners are found the other way round,
  // with room for a card that is turned a little.
  if(k.list.z==holeInk){
    float2 lo=float2((-1.5-k.a.z)/k.a.x,(-1.5-k.b.z)/k.b.y),hi=float2((1.5-k.a.z)/k.a.x,(1.5-k.b.z)/k.b.y);
    b=float4(max(b.xy,lo),min(b.zw,hi));
    if(b.w<=b.y)return out;
  }
  out.p=float2(v&1?b.z:b.x,v&2?b.w:b.y);
  float3 q=float3(out.p,1);
  out.at=float4(dot(k.a.xyz,q),dot(k.b.xyz,q),0,dot(k.c.xyz,q));
  return out;
}

struct Near {float d;float2 way;};
// How far p is from the outline, less than 0 inside, and which way.
static Near nearest(float2 p,const device float4 *lines,uint n){
  float best=1e9;float2 way=float2(0,1);int turns=0;
  for(uint i=0;i<n;i++){
    float4 l=lines[i];
    float2 ab=l.zw-l.xy,ap=p-l.xy,q=ap-ab*saturate(dot(ap,ab)/dot(ab,ab));
    float d=dot(q,q);
    if(d<best){best=d;way=d>1e-14?q:float2(-ab.y,ab.x);}
    bool below=l.y<=p.y;
    if(below!=(l.w<=p.y)){
      float side=ab.x*ap.y-ab.y*ap.x;
      if(below)turns+=side>0;else turns-=side<0;
    }
  }
  best=sqrt(best);
  return {turns!=0?-best:best,normalize(way)};
}
constant float2 spots[4]={float2(-.125,-.375),float2(.375,-.125),float2(-.375,.125),float2(.125,.375)};
static bool inside(float2 p,const device float4 *lines,uint n){
  int turns=0;
  for(uint i=0;i<n;i++){
    float4 l=lines[i];bool below=l.y<=p.y;
    if(below!=(l.w<=p.y)){
      float2 ab=l.zw-l.xy,ap=p-l.xy;float side=ab.x*ap.y-ab.y*ap.x;
      if(below)turns+=side>0;else turns-=side<0;
    }
  }
  return turns!=0;
}

// The second color only says how much is covered. As a layer the first one holds
// that as well, but less than 0, which is how solid things say it here.
struct Ink {float4 color [[color(0),index(0)]],hides [[color(0),index(1)]];};
static float4 inked(Corner in,const device Mark *marks,const device float4 *all,texture2d<float> picture){
  const device Mark &k=marks[in.id];
  const device float4 *lines=all+in.from;
  float2 p=in.p,gx=dfdx(p),gy=dfdy(p);
  if(k.list.z==pictureInk){
    constexpr sampler s(filter::linear,mip_filter::linear);
    float2 uv=(p-k.box.xy)/(k.box.zw-k.box.xy);
    return picture.sample(s,float2(uv.x,1-uv.y))*k.ink.a;
  }
  if(k.form.w>0){float2 u=unstretched(p.y,k.c.w,k.form.w);p.y=u.x;gx.y*=u.y;gy.y*=u.y;}

  if(k.list.z==solidInk){
    // The ray through this pixel goes on behind the front of the letter. The
    // first line it crosses on its way to the back is a wall.
    Near e=nearest(p,lines,in.count);
    float slope=max(length(float2(dot(gx,e.way),dot(gy,e.way))),1e-7),face=saturate(.5-(e.d-k.form.x)/slope);
    float4 wall=0;
    if(face<1){
      float open=0;
      for(int j=0;j<4;j++){
        float2 q=p+gx*spots[j].x+gy*spots[j].y,w=(q-k.more.xy)*k.more.z,n=0;
        if(inside(q,lines,in.count))continue;
        open+=1;
        float first=2;
        for(uint i=0;i<in.count;i++){
          float4 l=lines[i];float2 ab=l.zw-l.xy,ap=l.xy-q;
          float c=w.x*ab.y-w.y*ab.x;
          if(abs(c)<1e-12)continue;
          float u=(ap.x*ab.y-ap.y*ab.x)/c,v=(ap.x*w.y-ap.y*w.x)/c;
          if(u>=0&&u<first&&v>=0&&v<=1){first=u;n=float2(ab.y,-ab.x);}
        }
        if(first>1)continue;
        n=normalize(n);if(dot(n,w)>0)n=-n;
        wall+=float4(k.edge.rgb*(.62+.38*dot(n,float2(-.45,.89)))*(1-.55*first),1);
      }
      if(open>0)wall/=open;
    }
    return mix(wall,float4(k.ink.rgb,1),face)*k.ink.a;
  }

  Near e=nearest(p,lines,in.count);
  float slope=max(length(float2(dot(gx,e.way),dot(gy,e.way))),1e-7),d=e.d-k.form.x;
  if(k.list.z==ringInk){
    // Lines at even distances from the word, on their way out.
    float gap=k.more.y,reach=k.more.z;
    if(d<0||d>reach)return 0;
    float u=d/gap-k.more.x,off=abs(u-round(u))*gap/slope;
    float far=d/reach,fade=(1-far)*(1-far);
    float width=k.form.y*(1-.55*far);
    float line=saturate(width*.5-off+.5),glow=exp(-off/(width*2.2))*.28;
    float3 tint=mix(k.ink.rgb,k.edge.rgb,saturate(far*1.25));
    // Before the first ring there is a little room.
    fade*=smoothstep(0.,gap*.6,d);
    return float4(tint*(line+glow),line)*fade*k.ink.a;
  }
  if(k.list.z==holeInk){
    // The card around it ends softly too.
    float2 rim=min(p-k.box.xy,k.box.zw-p)/max(float2(length(float2(gx.x,gy.x)),length(float2(gx.y,gy.y))),1e-7);
    return float4(k.ink.rgb,1)*saturate(.5+d/slope)*saturate(min(rim.x,rim.y))*k.ink.a;
  }
  float cover=k.form.z>0?smoothstep(k.form.z,-k.form.z,d):k.form.y>0?saturate(k.form.y*.5-abs(d)/slope+.5):saturate(.5-d/slope);
  return float4(k.ink.rgb,1)*cover*k.ink.a;
}

fragment Ink wordInk(Corner in [[stage_in]],const device Mark *marks [[buffer(0)]],const device float4 *all [[buffer(1)]],constant float &layer [[buffer(2)]],texture2d<float> picture [[texture(0)]]){
  float4 c=inked(in,marks,all,picture);
  return {float4(c.rgb,layer>0?-c.a:c.a),float4(c.a)};
}

struct Sheet {float4 at [[position]];};
vertex Sheet wordSheet(uint v [[vertex_id]]){return {float4(v==1?3:-1,v==2?3:-1,0,1)};}
fragment float4 wordUnder(Sheet in [[stage_in]],texture2d<float> under [[texture(0)]]){return float4(under.read(uint2(in.at.xy)).rgb,1);}
