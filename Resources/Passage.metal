#include <metal_stdlib>
using namespace metal;

// Passage is an endless tunnel, sphere traced. The outline of the tunnel, the
// way its walls are built and its lighting are three separate blends, so any
// mix of them is a solid shape and every change is a continuous one.
// One unit is the distance between two hoops of light.
struct Tunnel {
    float4 camera;  // distance traveled, twist per unit, bend x, bend y
    float4 body;    // roll, opening, weight, units before the walls repeat
    float4 shape;   // triangle, square, arch, star
    float4 walls;   // frames, blocks, lace, petals
    float4 film;    // pixels, picture underneath, brightness, sway
    float4 hoopA,hoopB;   // light hoops, odd and even. w: haze, tube radius
    float4 left,right;    // side lights. w: gloss, metal
    float4 sky,ground;    // soft light from above and below. w: far light size, contrast
    float4 fog,far;       // haze and the light at the end. w: density, strength
    float4 skinA,skinB;   // wall colors. w: color drift with depth, unused
    float4 pulse[8];      // distance from the camera, strength, width, unused
};
constant float TAU=6.28318530718;
constant float REACH=26.0;

static float2 turn(float2 p,float a) {float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
static float hash(float3 p) {
    p=fract(p*float3(0.1031,0.1030,0.0973));
    p+=dot(p,p.yxz+33.33);
    return fract((p.x+p.y)*p.z);
}
static float inset(float2 d) {return length(max(d,0.0))+min(max(d.x,d.y),0.0);}

// How far out a point is, as if every outline were a circle: the wall stands
// where this equals the opening. Each has slope one, and so has any blend.
static float gauge(float2 q,float4 w) {
    float2 a=abs(q);
    float g=0;
    if(w.x>0) g+=w.x*(max(q.y,a.x*0.8660254-q.y*0.5)+0.24);
    if(w.y>0) g+=w.y*(max(a.x,a.y)+0.02);
    if(w.z>0) {
        float y=q.y-0.08;
        g+=w.z*max(y>0 ? length(float2(q.x,y)):a.x,0.26-q.y);
    }
    if(w.w>0) g+=w.w*(min(max(a.x,a.y),(a.x+a.y)*0.70710678)+0.14);
    return g;
}
// The tunnel turns and bends ahead of the camera, never at it.
static float3 unwind(float3 p,constant Tunnel &u) {
    float z=p.z;
    p.xy-=u.camera.zw*z*z;
    p.xy=turn(p.xy,-(u.body.x+u.camera.y*z));
    p.z=z+u.camera.x;
    return p;
}
static float3 rewind(float3 v,float z,constant Tunnel &u) {
    v.xy=turn(v.xy,u.body.x+u.camera.y*z);
    return v;
}

// Three generations of frames, each a third of the spacing of the last.
static float frames(float3 q,float e,constant Tunnel &u) {
    float open=u.body.y,w=u.body.z,d=open+0.40-e;
    float c=1,thick=0.105*w,rise=open;
    for(int i=0;i<3;++i) {
        float z=abs(q.z-c*round(q.z/c));
        d=min(d,inset(float2(rise-e,z-thick))-0.006);
        c/=3;thick*=0.33;rise+=0.125;
    }
    // The nearest of twelve ribs. Folded together, only two are left.
    float2 a=abs(q.xy);
    if(a.x>a.y) a=a.yx;
    float across=min(a.x,abs(a.x*0.8660254-a.y*0.5));
    d=min(d,max(open+0.17-e,across-0.028*w));
    return d;
}
// Cubes that split into eight smaller cubes, twice at most.
static float blocks(float3 q,float e,float3 way,constant Tunnel &u) {
    float open=u.body.y,near=open-0.12-e;
    if(near>0.02) return near;
    float size=0.5,wrap=u.body.w;
    float3 id=floor(q/size);
    float h=hash(float3(id.xy+40,fmod(id.z,wrap*2)+1));
    for(int i=0;i<2 && h>0.34;++i) {
        size*=0.5;id=floor(q/size);
        h=hash(float3(id.xy+90,fmod(id.z,wrap/size)+7*float(i+1)));
    }
    float3 mid=(id+0.5)*size,p=abs(q-mid);
    float lift=0.5+0.5*sin(u.film.w+h*TAU*3);
    float grow=smoothstep(-0.05,0.13,gauge(mid.xy,u.shape)-open+0.30*(h-0.4)*(0.55+0.45*lift));
    float3 b=p-(size*0.5-0.010/max(0.5,u.body.z))*grow+0.008*grow;
    float box=length(max(b,0.0))+min(max(b.x,max(b.y,b.z)),0.0)-0.008*grow;
    if(grow<0.10) box=1;
    // A cube only knows its own cell, so a ray may go no further than the
    // place where it leaves that cell.
    float3 edge=(size*0.5-sign(way)*(q-mid))/max(abs(way),1e-4);
    float leave=min(edge.x,min(edge.y,edge.z))*1.111+0.004;
    return min(min(box,leave),max(open+0.75-e,0.0));
}
// Solid rock with crosses cut through it at three scales.
static float lace(float3 q,float e,constant Tunnel &u) {
    float d=u.body.y-e,s=1,hole=3.0-0.42*(u.body.z-1);
    float3 p=q*2;
    p.xy+=1;
    for(int i=0;i<3;++i) {
        float3 a=fmod(p*s+4096,2.0)-1;
        s*=3;
        float3 r=abs(1-hole*abs(a));
        d=max(d,(min(max(r.x,r.y),min(max(r.y,r.z),max(r.z,r.x)))-1)/s*0.5);
    }
    return d;
}
// Hollow flutes that wind round the tunnel like the inside of a shell, with
// finer flutes winding the other way across them.
static float petals(float3 q,float e,constant Tunnel &u) {
    float a=atan2(q.x,q.y)/TAU,w=u.body.z;
    float f=abs(fract(a*8+q.z*0.5)*2-1),g=abs(fract(a*24-q.z)*2-1),v=abs(fract(q.z)*2-1);
    float cup=0.30*(1-pow(f,2.3/max(0.35,w)))+0.055*(1-g*g)*(1-0.7*f)+0.13*(1-v*v*v);
    return (u.body.y+cup-e)*0.50;
}
static float solid(float3 q,float e,float3 way,constant Tunnel &u) {
    float d=0;
    if(u.walls.x>0) d+=u.walls.x*frames(q,e,u);
    if(u.walls.y>0) d+=u.walls.y*blocks(q,e,way,u);
    if(u.walls.z>0) d+=u.walls.z*lace(q,e,u);
    if(u.walls.w>0) d+=u.walls.w*petals(q,e,u);
    return d;
}
// Distance to the nearest hoop of light, which hangs halfway between frames.
static float hoop(float3 q,float e,constant Tunnel &u) {
    return length(float2(e-u.body.y-0.045,q.z-floor(q.z)-0.5));
}
static float field(float3 p,constant Tunnel &u) {
    float3 q=unwind(p,u);
    return solid(q,gauge(q.xy,u.shape),float3(0),u);
}
static float3 normal(float3 p,float h,constant Tunnel &u) {
    const float2 k=float2(1,-1);
    float3 n=k.xyy*field(p+k.xyy*h,u)+k.yyx*field(p+k.yyx*h,u)+k.yxy*field(p+k.yxy*h,u)+k.xxx*field(p+k.xxx*h,u);
    // On a ridge no way is up. One pixel without a number would spread through
    // the glow and blacken the picture.
    float long2=dot(n,n);
    return long2>1e-16 ? n*rsqrt(long2):float3(0,0,-1);
}
static float3 lampColor(float cell,constant Tunnel &u) {
    float odd=0.5-0.5*cos(cell*TAU*0.5);
    return mix(u.hoopA.rgb,u.hoopB.rgb,odd);
}
static float wavefront(float z,constant Tunnel &u) {
    float s=0;
    for(int i=0;i<8;++i) {
        if(u.pulse[i].y<=0) break;
        float d=(z-u.pulse[i].x)/u.pulse[i].z;
        s+=u.pulse[i].y*exp(-d*d);
    }
    return s;
}
static float3 haze(float3 ray,constant Tunnel &u) {
    float off=1-ray.z;
    return u.fog.rgb+u.far.rgb*u.far.w*(exp(-off*26/u.sky.w)+0.32*exp(-off*5/u.sky.w));
}

struct Hit {float t;float lamp;float3 glow;float cell;};
static Hit march(float3 from,float3 ray,int steps,float start,float reach,float jitter,float grain,constant Tunnel &u) {
    Hit h;h.t=start;h.lamp=0;h.glow=0;h.cell=0;
    float bulb=u.hoopB.w*(0.45+0.55*u.body.z),shine=u.hoopA.w;
    bool lit=bulb>0.0003;
    for(int i=0;i<steps;++i) {
        float3 p=from+ray*h.t,q=unwind(p,u);
        // The ray's heading in the straightened tunnel. Only the blocks ask.
        float3 way=u.walls.y>0 ? float3(turn(ray.xy-2*u.camera.zw*p.z*ray.z,-(u.body.x+u.camera.y*p.z))+u.camera.y*ray.z*float2(q.y,-q.x),ray.z):float3(0);
        float e=gauge(q.xy,u.shape),d=solid(q,e,way,u)*0.90;
        float away=h.t+from.z,lamp=9;
        if(lit) {
            // A hoop thinner than a pixel is drawn a pixel wide, but fainter.
            float tube=max(bulb,2.0*grain*h.t);
            lamp=hoop(q,e,u);
            float cell=floor(q.z);
            float go=min(d,max(lamp-tube,0.012));
            float veil=exp(-away*u.fog.w*0.8);
            h.glow+=lampColor(cell,u)*veil*(shine*go/(lamp*lamp*9+0.05));
            if(lamp<tube) {h.lamp=bulb/tube;h.cell=cell;return h;}
            d=min(d,max(lamp-tube*0.8,0.004));
        }
        float eps=grain*h.t+0.0004;
        if(d<eps) return h;
        h.t+=i==0 ? d*jitter:d;
        if(h.t>reach) break;
    }
    if(h.t>reach) h.t=-1;
    return h;
}
static float3 shade(float3 p,float3 ray,float3 n,float open,constant Tunnel &u) {
    float3 q=unwind(p,u);
    float e=gauge(q.xy,u.shape),cell=floor(q.z);
    float deep=e-u.body.y;
    // Two stones, laid by row and by how far back a face is set.
    float drift=0.5+0.5*sin(cell*TAU*0.5+0.7+deep*5+u.skinA.w*p.z);
    float3 skin=mix(u.skinA.rgb,u.skinB.rgb,smoothstep(0.15,0.85,drift));
    float gloss=u.left.w,metal=u.right.w;
    float3 view=-ray;
    float facing=saturate(dot(n,view));
    // Hoops on both sides of the point light it. Their direction runs along
    // the slope of the gauge and the axis.
    float2 g=float2(gauge(q.xy+float2(0.01,0),u.shape)-e,gauge(q.xy+float2(0,0.01),u.shape)-e)*100;
    float3 light=0,shine=0;
    for(int k=-1;k<=1;++k) {
        float z=cell+float(k)+0.5-q.z,out=u.body.y+0.045-e;
        float3 l=float3(g*out,z);
        float far2=dot(l,l)+0.004;
        l=rewind(l/sqrt(far2),p.z,u);
        float3 c=lampColor(cell+float(k),u)/(0.16+far2*5.5);
        light+=c*saturate(dot(n,l)*0.82+0.18);
        float3 half3way=normalize(l+view);
        shine+=c*pow(saturate(dot(n,half3way)),24+90*gloss)*(1+5*gloss);
    }
    light*=mix(0.4,1.0,open);
    float3 a=normalize(float3(-0.86,0.42,-0.36)),b=normalize(float3(0.86,-0.20,-0.42));
    float wa=saturate(dot(n,a)*0.80+0.20),wb=saturate(dot(n,b)*0.80+0.20);
    light+=(u.left.rgb*wa*wa+u.right.rgb*wb*wb)*open;
    shine+=(u.left.rgb*pow(saturate(dot(n,normalize(a+view))),18+60*gloss)+u.right.rgb*pow(saturate(dot(n,normalize(b+view))),18+60*gloss))*(0.4+2.2*gloss)*open;
    light+=mix(u.ground.rgb,u.sky.rgb,0.5+0.5*n.y)*pow(open,u.ground.w);
    // The end of the tunnel lights every face turned toward it.
    float3 last=u.far.rgb*u.far.w;
    light+=last*0.30*saturate(n.z*0.7+0.3)*open;
    float rim=pow(1-facing,4.0);
    shine+=last*rim*(0.25+0.6*gloss)*saturate(n.z+0.6)*open;
    float3 flash=(lampColor(cell,u)*0.10+last*0.25+u.left.rgb*0.35+u.right.rgb*0.35+u.sky.rgb*0.5)*wavefront(p.z,u);
    light+=flash*(0.5+0.5*open);
    shine+=flash*rim;
    float3 tint=mix(float3(0.05),skin,metal);
    return skin*light*(1-0.72*metal)+tint*shine*(0.4+gloss);
}
static float shelter(float3 p,float3 n,constant Tunnel &u) {
    float o=0,w=1;
    for(int i=1;i<=4;++i) {
        float h=0.028*float(i*i);
        o+=w*max(0.0,h-field(p+n*h,u)*1.1);
        w*=0.62;
    }
    return saturate(1-2.3*o);
}
// The picture without the glow of the hoops and the reflections, which come back
// in `shine`. Nothing is hit before `clear`. A plain look leaves reflections out.
static float4 look(float2 pixel,float clear,bool plain,thread float3 &shine,constant Tunnel &u) {
    float size=u.film.x;
    float2 uv=pixel/size*2-1;uv.y=-uv.y;
    float3 ray=normalize(float3(uv,0.86));
    float jitter=0.55+0.45*fract(52.9829189*fract(dot(floor(pixel),float2(0.06711056,0.00583715))));
    float grain=0.55/size;
    Hit h=march(0,ray,120,max(0.05,clear),REACH,jitter,grain,u);
    float3 col;
    float3 sky=haze(ray,u);
    float depth=REACH;
    shine=h.glow;
    if(h.t<0) col=sky;
    else {
        depth=h.t;
        float3 p=ray*h.t,mirrored=0;
        if(h.lamp>0) col=(lampColor(h.cell,u)*3.2+0.8*max(max(u.hoopA.r,u.hoopA.g),u.hoopA.b))*h.lamp;
        else {
            float3 n=normal(p,0.0008+grain*h.t*1.6,u);
            float open=shelter(p,n,u);
            col=shade(p,ray,n,open,u);
            float gloss=u.left.w,metal=u.right.w;
            float f=0.06+0.94*pow(1-saturate(dot(n,-ray)),5.0);
            // Reflections too faint to see are not worth a second ray.
            float mirror=gloss*mix(f,0.55+0.45*f,metal)*(0.35+0.65*open)*(1-smoothstep(7.0,11.0,h.t));
            mirror=plain ? 0:max(0.0,mirror-0.03)*1.06;
            if(mirror>0) {
                float3 r=reflect(ray,n),seen;
                float3 q=p+n*0.012;
                Hit m=march(q,r,34,0.02,9,1,0.004,u);
                if(m.lamp>0) seen=lampColor(m.cell,u)*2.0*m.lamp;
                else if(m.t<0) seen=haze(normalize(r),u)*0.7;
                else {
                    float3 s=q+r*m.t;
                    seen=shade(s,r,normal(s,0.004,u),0.7,u);
                    seen=mix(seen,sky,1-exp(-pow(max(0.0,s.z)*u.fog.w,1.5)));
                }
                seen+=m.glow;
                mirrored=seen*mix(float3(1),mix(u.skinA.rgb,u.skinB.rgb,0.5)*1.6,metal)*mirror;
            }
        }
        float thick=max(1-exp(-pow(p.z*u.fog.w,1.5)),smoothstep(REACH*0.72,REACH,h.t));
        col=mix(col,sky,thick);
        shine+=mirrored*(1-thick);
    }
    // A pulse also lights the air it passes through.
    for(int i=0;i<8;++i) {
        if(u.pulse[i].y<=0) break;
        float along=u.pulse[i].x/max(0.2,ray.z);
        if(along<h.t || h.t<0) col+=(u.hoopA.rgb*0.012+u.far.rgb*u.far.w*0.03+u.sky.rgb*0.05)*u.pulse[i].y*exp(-along*u.fog.w);
    }
    return float4(max(col,0.0),depth);
}

kernel void tunnel(texture2d<float,access::write> out [[texture(0)]],texture2d<float,access::write> shine [[texture(1)]],constant Tunnel &u [[buffer(0)]],uint2 id [[thread_position_in_grid]]) {
    float3 more;
    out.write(look(float2(id)+0.5,0,false,more,u),id);
    shine.write(float4(more,1),id);
}
static float3 press(float3 c) {return c/(1+max(c.r,max(c.g,c.b)));}
static float3 lift(float3 c) {return c/max(0.02,1-max(c.r,max(c.g,c.b)));}
// What a pixel and its four neighbors saw, and whether an edge runs between them.
struct Spot {float4 seen[5];float3 here,tone;float clear;bool edge;};
constant int2 NEAR[5]={int2(0,0),int2(1,0),int2(-1,0),int2(0,1),int2(0,-1)};
static uint2 beside(uint2 id,int i,uint n) {return uint2(clamp(int2(id)+NEAR[i],0,int(n)-1));}
static Spot spot(texture2d<float,access::read> raw,texture2d<float,access::read> shine,uint2 id) {
    Spot s;s.clear=REACH;
    float3 lo=1,hi=0;
    for(int i=0;i<5;++i) {
        uint2 q=beside(id,i,raw.get_width());
        s.seen[i]=raw.read(q);
        float3 whole=s.seen[i].rgb+shine.read(q).rgb,c=press(whole);
        if(i==0) {s.tone=c;s.here=whole;}
        lo=min(lo,c);hi=max(hi,c);s.clear=min(s.clear,s.seen[i].a);
    }
    float3 span=hi-lo;
    s.edge=!(max(span.r,max(span.g,span.b))<0.08 || s.seen[0].a>13);
    return s;
}
// Edges get two more rays. Flat areas keep the one they have. Edges are thin, so
// the threads of a tile first list their pixels and then share them out. Otherwise
// a whole block of threads would wait wherever a line passes. See Take.tiles.
kernel void edges(texture2d<float,access::read> raw [[texture(0)]],texture2d<float,access::write> out [[texture(1)]],texture2d<float,access::read> shine [[texture(2)]],
                  constant Tunnel &u [[buffer(0)]],uint2 tile [[threadgroup_position_in_grid]],uint2 at [[thread_position_in_threadgroup]]) {
    threadgroup ushort list[1024];
    threadgroup atomic_uint listed,taken;
    if(at.x+at.y==0) {atomic_store_explicit(&listed,0,memory_order_relaxed);atomic_store_explicit(&taken,0,memory_order_relaxed);}
    threadgroup_barrier(mem_flags::mem_threadgroup);
    uint n=raw.get_width();
    for(uint k=0;k<8;++k) {
        uint2 own=at*uint2(4,2)+uint2(k&3,k>>2),id=tile*32+own;
        if(any(id>=n)) continue;
        Spot s=spot(raw,shine,id);
        if(s.edge) list[atomic_fetch_add_explicit(&listed,1,memory_order_relaxed)]=ushort(own.x|own.y<<5);
        else out.write(float4(s.here,s.seen[0].a),id);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    uint all=atomic_load_explicit(&listed,memory_order_relaxed);
    const float2 grid[2]={float2(-0.33,-0.17),float2(0.33,0.17)};
    for(uint k;(k=atomic_fetch_add_explicit(&taken,1,memory_order_relaxed))<all;) {
        uint2 id=tile*32+uint2(list[k]&31,list[k]>>5);
        Spot s=spot(raw,shine,id);
        float3 sum=s.tone;
        for(int i=0;i<2;++i) {
            // These rays pass between the ones already drawn, so they start just
            // before the nearest of those ended. Glow and reflections are the ones
            // of whichever neighbor saw the same thing.
            float3 rest;
            float4 c=look(float2(id)+0.5+grid[i],s.clear*0.985-0.02,true,rest,u);
            int same=0;
            for(int j=1;j<5;++j) if(abs(s.seen[j].a-c.a)<abs(s.seen[same].a-c.a)) same=j;
            sum+=press(c.rgb+shine.read(beside(id,same,n)).rgb);
        }
        out.write(float4(lift(sum/3),s.seen[0].a),id);
    }
}
kernel void develop(texture2d<float,access::write> out [[texture(0)]],texture2d<float,access::read> raw [[texture(1)]],
                    texture2d<float> tight [[texture(2)]],texture2d<float> broad [[texture(3)]],
                    texture2d<float,access::read> under [[texture(4)]],constant Tunnel &u [[buffer(0)]],
                    uint2 id [[thread_position_in_grid]]) {
    constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
    float n=u.film.x;
    float2 uv=(float2(id)+0.5)/n,c=uv*2-1;
    float3 col=raw.read(id).rgb;
    col=col*0.86+tight.sample(s,uv).rgb*0.16+broad.sample(s,uv).rgb*0.13;
    col*=1.12*(1-0.16*dot(c,c));
    // A filmic shoulder that lets very bright color run to white.
    float peak=max(col.r,max(col.g,col.b));
    col+=max(0.0,peak-1.4)*0.10;
    col=saturate(col*(2.51*col+0.03)/(col*(2.43*col+0.59)+0.14));
    col=mix(col,col*col*(3-2*col),0.12);
    col=pow(col,float3(1/2.2))*u.film.z;
    col+=(hash(float3(float2(id),3))-0.5)/255;
    if(u.film.y>0.5) col=1-(1-saturate(col))*(1-under.read(id).rgb);
    out.write(float4(saturate(col),1),id);
}
