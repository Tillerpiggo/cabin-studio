#include <metal_stdlib>
using namespace metal;

// A small film studio for models. Everything built from them shares these
// materials, lights and lenses. An instrument can add functions of its own in a
// second file, which is compiled behind this one and may use all of it.
//
// Colors are linear light here. Only `develop` turns them into a picture.

struct World {
    float4x4 view,project,shade;   // world to camera, to the picture, to the key light's shadow
    float4 eye;                    // where the camera is, width of the picture
    float4 clock;                  // beat, seconds, exposure, 1 with a world of its own or 0 over other instruments
    float4 key,sun;                // towards the key light and its softness; its color and how dark shadows are
    float4 top,middle,bottom;      // the surroundings above + how far the key light reaches or 0, at the horizon + how soft it ends, and below + radius where a round floor ends sharply or 0
    float4 fog;                    // color, density for each unit of distance
    float4 air;                    // distance where fog begins, how fast it thins with height, height of the floor, 1 in the mirror
    float4 ground,mirror;          // the floor's color and roughness; reflection, ripple, radius of its edge, how much of the key light it shows
    float4 lens;                   // focus distance, aperture, bloom, vignette
    float4 count;                  // cards, lamps, grain, occlusion
    float4 stars;                  // stars, how they twinkle, clouds of dust, water rings in use
    float4 aurora,veil;            // its lower color and how strong; its upper color and how it waves
    float4 moon,halo;              // towards the moon, its size; its color, the glow around it
    float4 wire,drift;             // the color of wire; how far the water has moved, 1 if the picture is a layer, 1 if its floor is already there
    float4 rings[16];              // on the water: place, how far it has spread, height
    float4 cards[24];              // softboxes: towards + half width, up + half height, color + softness, below 0 if the floor does not show it
    float4 lamps[48];              // small lights: place + reach, color + size
};
struct Corner {packed_short4 at;packed_short2 normal;packed_uchar4 color,extra;packed_half2 uv;};
struct Shape {float4 center,extent,motion;};  // motion: poses, corners, 1 with strands, -
struct Prop {
    float4 x,y,z,tint,glow,move;
    float4 skin;   // how much it is gold, glass, wire, wet. Below 0 the last is how much it mirrors what stands on the floor
    float4 run;    // how far light has come along a stem, how softly it ends, how bright its head is, how much only the outline glows (then it runs up the model as a ring)
};
struct Material {
    float4 base;      // color, opacity
    float4 surface;   // metal, rough, coat, kind: 0 solid, 1 glass, 2 plain light
    float4 glow;      // light it gives off, how much of it only shows with `Prop.glow`
    float4 skin;      // light that shines through, how much
    float4 film;      // rainbow film: amount, thickness; -, bits of the maps it has
};
struct Moved {packed_short4 at;};
struct Point {
    float4 clip [[position]];
    float side [[clip_distance]];
    float3 at;half3 normal,color;half4 extra;float2 uv;
    half4 tint [[flat]],glow [[flat]];float4 move [[flat]];half4 skin [[flat]],run [[flat]],crack [[flat]];uint material [[flat]];
};
// The same as it arrives at a pixel, where the cut is already made.
struct Seen {
    float4 clip [[position]];
    float3 at;half3 normal,color;half4 extra;float2 uv;
    half4 tint [[flat]],glow [[flat]];float4 move [[flat]];half4 skin [[flat]],run [[flat]],crack [[flat]];uint material [[flat]];
};
struct Painted {half4 color [[color(0)]];half2 deep [[color(1)]];};   // deep: distance, share of soft light

constexpr sampler smooth_(filter::linear,address::clamp_to_edge);
constexpr sampler tiled(filter::linear,mip_filter::linear,max_anisotropy(4),address::repeat);
constexpr sampler misted(filter::linear,mip_filter::linear,address::clamp_to_edge);
constexpr sampler shady(filter::linear,compare_func::greater_equal,address::clamp_to_edge);

// MARK: Small tools
static float sq(float x) {return x*x;}
static float hash11(float p) {p=fract(p*0.1031);p*=p+33.33;p*=p+p;return fract(p);}
static float hash21(float2 p) {float3 q=fract(float3(p.xyx)*0.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
static float3 hash33(float3 p) {p=fract(p*float3(0.1031,0.1030,0.0973));p+=dot(p,p.yxz+33.33);return fract((p.xxy+p.yxx)*p.zyx);}
static float noise3(float3 p) {
    float3 i=floor(p),f=fract(p);f=f*f*(3-2*f);
    float n=0;
    for(int k=0;k<8;k++) {
        float3 o=float3(k&1,(k>>1)&1,k>>2),w=mix(1-f,f,o);
        n+=w.x*w.y*w.z*hash33(i+o).x;
    }
    return n;
}
static float fbm3(float3 p) {float a=0,g=0.5;for(int i=0;i<4;i++) {a+=g*noise3(p);p=p*2.03+17.1;g*=0.5;}return a;}
static float3 rotate(float3 p,float3 axis,float a) {float c=cos(a),s=sin(a);return p*c+cross(axis,p)*s+axis*dot(axis,p)*(1-c);}
static float luma(float3 c) {return dot(c,float3(0.2126,0.7152,0.0722));}
// Spread evenly from pixel to pixel, for softening steps.
static float dapple(float2 p) {return fract(52.9829189*fract(dot(p,float2(0.06711056,0.00583715))));}
static float3 unfold(float2 e) {float3 n=float3(e,1-abs(e.x)-abs(e.y));float t=saturate(-n.z);n.xy+=select(float2(t),float2(-t),n.xy>=0);return normalize(n);}
static float3 warm(float3 c) {return c*c*(c*0.305306011+0.682171111)+c*0.012522878;}  // sRGB to light

// MARK: Surroundings
// What is seen in a direction by a surface of some roughness: a sky in three
// colors, and softboxes that blur as the surface gets rougher.
static float3 heaven(constant World &w,float3 d,float rough) {
    float y=d.y,k=mix(0.55,1.0,rough);
    float3 c=y>0 ? mix(w.middle.rgb,w.top.rgb,pow(saturate(y),k)):mix(w.middle.rgb,w.bottom.rgb,pow(saturate(-y),k*0.7));
    return mix(c,mix(w.bottom.rgb,w.top.rgb,0.5+0.5*y)*0.5+w.middle.rgb*0.5,rough*rough*0.8);
}
static float3 surround(constant World &w,float3 d,float rough,bool floor=false) {
    float3 c=heaven(w,d,rough);
    float wide=rough*rough*1.5+0.004;
    for(int i=0;i<int(w.count.x);i++) {
        float4 a=w.cards[3*i],b=w.cards[3*i+1],l=w.cards[3*i+2];
        float f=dot(d,a.xyz);
        // Some softboxes are kept off the floor.
        if(f<=0.02 || (floor && l.w<0)) continue;
        float2 q=float2(dot(d,cross(b.xyz,a.xyz)),dot(d,b.xyz))/f,e=abs(q)-float2(a.w,b.w);
        float s=abs(l.w)+wide;
        float2 m=smoothstep(s,-s,e);
        float share=a.w*b.w/((a.w+wide)*(b.w+wide));
        c+=l.rgb*m.x*m.y*share;
    }
    return c;
}
// All of the light that falls on a matt surface.
static float3 ambient(constant World &w,float3 n) {
    float3 c=mix(w.bottom.rgb,w.top.rgb,0.5+0.5*n.y)*0.55+w.middle.rgb*0.45;
    for(int i=0;i<int(w.count.x);i++) {
        float4 a=w.cards[3*i],b=w.cards[3*i+1],l=w.cards[3*i+2];
        float open=min(a.w*b.w*4/M_PI_F,1.0);
        c+=l.rgb*open*saturate(dot(n,a.xyz)*0.8+0.2);
    }
    return c;
}

// MARK: Light on a surface
struct Surface {float3 at,n,v,color;float metal,rough,coat,ao;float3 skin;float thin;float2 film;};
static float3 schlick(float3 f0,float u) {float x=pow(saturate(1-u),5);return f0+(1-f0)*x;}
static float3 filmed(float3 f0,float2 film,float u) {
    float3 c=0.5+0.5*cos(6.2831853*(film.y*u+float3(0,0.33,0.67)));
    return mix(f0,c*max(max(f0.r,max(f0.g,f0.b)),0.35),film.x);
}
// How much of the surroundings a surface mirrors (Karis).
static float3 mirrored(float3 f0,float rough,float u) {
    float4 r=rough*float4(-1,-0.0275,-0.572,0.022)+float4(1,0.0425,1.04,-0.04);
    float a=min(r.x*r.x,exp2(-9.28*u))*r.x+r.y;
    return f0*(-1.04*a+r.z)+(1.04*a+r.w);
}
// One small light: what it adds, already colored.
static float3 lit(thread const Surface &s,float3 f0,float3 l,float3 light,float size) {
    float3 h=s.v+l;h*=rsqrt(max(dot(h,h),1e-12));
    float nl=dot(s.n,l),nv=max(1e-3,dot(s.n,s.v)),nh=saturate(dot(s.n,h)),vh=saturate(dot(s.v,h));
    float wrap=0.35*s.thin,day=saturate((nl+wrap)/(1+wrap));
    float3 c=s.color*(1-s.metal)*day/M_PI_F;
    if(s.thin>0) c+=s.skin*s.thin*(0.35*pow(saturate(dot(s.v,-normalize(l+s.n*0.35))),3)+0.18*saturate(0.5-0.5*nl))/M_PI_F*2;
    if(nl>0) {
        float a=clamp(s.rough*s.rough+size,0.002,1.0),d=a*a/(M_PI_F*sq(nh*nh*(a*a-1)+1)),k=a*0.5;
        float g=0.25/((nl*(1-k)+k)*(nv*(1-k)+k));
        c+=schlick(f0,vh)*min(d*g,40.0)*nl;
        if(s.coat>0) {float b=0.012+size,e=b*b/(M_PI_F*sq(nh*nh*(b*b-1)+1));c+=s.coat*(0.04+0.96*pow(1-vh,5))*min(e*0.25,60.0)*nl;}
    }
    return c*light;
}
static float shaded(constant World &w,depth2d<float> map,float3 at,float3 n,float2 pixel) {
    // A spotlight only lights a round place.
    float pool=w.top.w>0 ? 1-smoothstep(1-w.middle.w,1+w.middle.w,length((w.shade*float4(at,1)).xy)/w.top.w):1;
    if(w.sun.w<=0 || pool<=0) return pool;
    float3 p=(w.shade*float4(at+n*w.key.w*0.6,1)).xyz;
    float2 uv=p.xy*float2(0.5,-0.5)+0.5;
    if(any(uv<=0) || any(uv>=1)) return pool;
    float turn=dapple(pixel)*6.2831853,sum=0,wide=w.key.w*0.5*length(float3(w.shade[0].x,w.shade[1].x,w.shade[2].x));
    for(int i=0;i<10;i++) {
        float r=sqrt((i+0.5)/10),a=turn+i*2.3999632;
        sum+=map.sample_compare(shady,uv+float2(cos(a),sin(a))*r*wide,p.z+0.0008);
    }
    return mix(1.0,sum/10,w.sun.w)*pool;
}
// Everything that lights a surface. `soft` is the part that corners keep out.
static float3 daylight(thread const Surface &s,constant World &w,float shade,thread float &soft,bool floor=false) {
    float3 f0=filmed(mix(float3(0.04),s.color,s.metal),s.film,saturate(dot(s.n,s.v)));
    float nv=saturate(dot(s.n,s.v)),dim=s.ao;
    float3 r=reflect(-s.v,s.n);
    float3 all=ambient(w,s.n);
    if(s.thin>0) all+=ambient(w,-s.n)*s.skin*s.thin*0.7;
    // Corners hide the surroundings from a mirror too.
    float closed=saturate(pow(nv+dim,exp2(-16*s.rough-1))-1+dim);
    float3 around=all*s.color*(1-s.metal)*dim+surround(w,r,s.rough,floor)*mirrored(f0,s.rough,nv)*closed;
    if(s.coat>0) around=around*(1-0.5*s.coat*pow(1-nv,5))+surround(w,r,0.06)*s.coat*(0.04+0.96*pow(1-nv,5))*closed;
    float3 c=lit(s,f0,w.key.xyz,w.sun.rgb*shade,0.0)*mix(1.0,dim,0.4);
    for(int i=0;i<int(w.count.y);i++) {
        float4 a=w.lamps[2*i],b=w.lamps[2*i+1];
        float3 l=a.xyz-s.at;float d2=dot(l,l),d=sqrt(d2),x=saturate(1-sq(d2/(a.w*a.w)));
        if(x<=0) continue;
        c+=lit(s,f0,l/max(d,1e-4),b.rgb*x*x/(d2+b.w*b.w+0.02),saturate(b.w/max(d,0.05))*0.3)*mix(1.0,dim,0.5);
    }
    soft=saturate(luma(around)/max(1e-4,luma(around)+luma(c)));
    return around+c;
}
// Distance and height turn things into air.
static float misty(constant World &w,float3 at) {
    float3 d=at-w.eye.xyz;float far=max(0.0,length(d)-w.air.x);
    float low=exp(-max(0.0,(at.y+w.eye.y)*0.5-w.air.z)*w.air.y);
    return 1-exp(-w.fog.w*far*low);
}
// Four samples make up a pixel. Between them, light is kept in a form that
// never reaches 1, or a very bright edge would drown the other three and be a
// staircase. `unpack` turns the pixel back into light.
static float top3(float3 c) {return max(c.r,max(c.g,c.b));}
static float3 held(constant World &w,float3 c) {return w.air.w>0.5 ? c:c/(1+top3(c));}
kernel void unpack(texture2d<float,access::write> out [[texture(0)]],texture2d<float,access::read> in [[texture(1)]],uint2 tid [[thread_position_in_grid]]) {
    float4 c=in.read(tid);float a=max(c.a,1e-4);
    float3 q=c.rgb/a;
    out.write(float4(q/max(1-top3(q),1/64.0)*a,c.a),tid);
}
static Painted finished(constant World &w,float3 c,float3 at,float alpha,float soft) {
    float m=misty(w,at),d=distance(at,w.eye.xyz);
    Painted o;
    // Over other instruments there is no air to turn into, so things fade away.
    c=clamp(c,0.0,60.0);
    if(w.clock.w>0.5) {
        // Light on clear things is added to what is behind them. In the form
        // that never reaches 1, that is a bit of cover.
        c=held(w,mix(c,w.fog.rgb,m)*alpha);
        if(w.air.w<0.5) alpha+=top3(c)*(1-alpha);
    }else{alpha*=1-m;c=held(w,c)*alpha;}
    o.color=half4(half3(c),half(alpha));
    o.deep=half2(half(d),half(soft*(1-m)));
    return o;
}

// MARK: Models
static float3 placed(constant Shape &s,const device Corner &c) {return s.center.xyz+float3(c.at[0],c.at[1],c.at[2])/32767*s.extent.xyz;}
static Point cast_(constant World &w,constant Material *materials,const device Corner &c,const device Prop &p,float3 at,float3 n) {
    Point o;
    float4 q=float4(at,1);
    float3 world=float3(dot(p.x,q),dot(p.y,q),dot(p.z,q));
    o.at=world;o.clip=w.project*(w.view*float4(world,1));
    o.side=w.air.w>0.5 ? world.y-w.air.z:1;
    // Normals turn with the inverse transpose, which the cross products are.
    float3 a=p.x.xyz,b=p.y.xyz,d=p.z.xyz;
    o.normal=half3(normalize(float3(dot(cross(b,d),n),dot(cross(d,a),n),dot(cross(a,b),n))));
    uint m=c.extra[3];
    o.material=m;
    o.color=half3(warm(float3(c.color[0],c.color[1],c.color[2])/255)*materials[m].base.rgb);
    o.extra=half4(c.extra[0],c.extra[1],c.extra[2],c.color[3])/255;   // glow, along, thin, open
    // What only glows at its outline is measured by height, not along stems.
    if(p.run.w>0) o.extra.y=half(c.at[1]/65534.0+0.5);
    o.uv=float2(half2(c.uv));o.tint=half4(p.tint);o.glow=half4(p.glow);o.move=p.move;o.skin=half4(p.skin);o.run=half4(p.run);o.crack=0;
    return o;
}
static float3 upright(const device Corner &c) {return unfold(float2(c.normal[0],c.normal[1])/32767);}
// Hairs, stems and blades never get thinner than a pixel. They would be dashes.
static float3 spun(constant World &w,constant Shape &s,const device Prop &p,const device half4 *strands,uint v,float3 at) {
    if(s.motion.z<=0) return at;
    float3 out=float3(strands[v].xyz);
    float wide=length(out)*length(float3(p.x.x,p.y.x,p.z.x));
    if(wide<=0) return at;
    float4 q=float4(at,1);
    float least=1.3*distance(float3(dot(p.x,q),dot(p.y,q),dot(p.z,q)),w.eye.xyz)/(w.project[1].y*w.eye.w);
    return at+out*(clamp(least/wide,1.0,8.0)-1);
}
// `Prop.move` for plain models: how far the baked motion is, sway, twist, how
// far it has melted.
static Point posed(uint v,uint i,const device Corner *corners,const device Prop *props,constant World &w,constant Shape &s,constant Material *materials,const device Moved *motion,const device half4 *strands) {
    const device Corner &c=corners[v];const device Prop &p=props[i];
    float3 at=placed(s,c),n=upright(c);
    if(s.motion.x>1) {
        // The model's own motion, a few poses that repeat.
        float f=fract(p.move.x)*s.motion.x;uint count=uint(s.motion.x),size=uint(s.motion.y),a=uint(f)%count,b=(a+1)%count;
        const device Moved &x=motion[a*size+v],&y=motion[b*size+v];
        float k=fract(f);
        at=s.center.xyz+mix(float3(x.at[0],x.at[1],x.at[2]),float3(y.at[0],y.at[1],y.at[2]),k)/32767*s.extent.xyz;
        ushort2 e=ushort2(as_type<ushort>(short(x.at[3])),as_type<ushort>(short(y.at[3])));
        float4 q=float4(e.x&255,e.x>>8,e.y&255,e.y>>8)/127.5-1;
        n=normalize(mix(unfold(q.xy),unfold(q.zw),k));
    }
    at=spun(w,s,p,strands,v,at);
    if(p.move.z != 0) {float a=p.move.z*(at.y-s.center.y);at=rotate(at,float3(0,1,0),a);n=rotate(n,float3(0,1,0),a);}
    if(p.move.y != 0) {
        float h=at.y-(s.center.y-s.extent.y),b=p.move.y*h;
        at=float3(at.x+b*h*0.5,at.y-abs(b)*h*0.12,at.z);n=normalize(n+float3(0,-b*n.x,0));
    }
    if(p.move.w>0) {
        // Like wax. It sinks into itself, some of it sooner than the rest, and
        // spreads out over the floor in a slow puddle.
        float big=max(s.extent.x,max(s.extent.y,s.extent.z)),tall=2*s.extent.y,low=s.center.y-s.extent.y,h=(at.y-low)/tall;
        float2 q=(at.xz-s.center.xz)/big;
        float drip=noise3(float3(q*2.3+4.1,h*0.7)),fine=noise3(float3(q*7.1-2.7,h*1.6)),gone=saturate(p.move.w*(0.55+0.75*drip+0.35*fine));
        float k=mix(1.0,0.10+0.16*drip,gone*(0.35+0.65*gone)),wide=1+gone*gone*(1.15*(1-h)+0.30)+0.16*sin(h*9+drip*8)*gone*(1-gone);
        float2 creep=float2(noise3(float3(q*1.7,9.3+w.clock.x*0.11)),noise3(float3(q*1.7,27.1+w.clock.x*0.11)))-0.5;
        at=float3(s.center.x,low,s.center.z)+float3(q.x*big*wide,h*tall*k,q.y*big*wide)+float3(creep.x,0,creep.y)*gone*gone*big*0.7;
        n=normalize(float3(n.x/wide,n.y/max(k,0.12)*0.6+0.4*n.y,n.z/wide)+float3(creep.x,0,creep.y)*gone*0.5);
    }
    return cast_(w,materials,c,p,at,n);
}
vertex Point propCorner(uint v [[vertex_id]],uint i [[instance_id]],const device Corner *corners [[buffer(0)]],const device Prop *props [[buffer(1)]],
                        constant World &w [[buffer(2)]],constant Shape &s [[buffer(3)]],constant Material *materials [[buffer(4)]],
                        const device Moved *motion [[buffer(5)]],const device half4 *strands [[buffer(8)]]) {return posed(v,i,corners,props,w,s,materials,motion,strands);}
struct Dark {float4 clip [[position]];};
vertex Dark propShade(uint v [[vertex_id]],uint i [[instance_id]],const device Corner *corners [[buffer(0)]],const device Prop *props [[buffer(1)]],
                      constant World &w [[buffer(2)]],constant Shape &s [[buffer(3)]],constant Material *materials [[buffer(4)]],
                      const device Moved *motion [[buffer(5)]],const device half4 *strands [[buffer(8)]]) {
    Point p=posed(v,i,corners,props,w,s,materials,motion,strands);
    return {w.shade*float4(p.at,1)};
}
// The model in shards that fly out and tumble. `Prop.move`: how hard it burst,
// how long ago, how brightly the cracks glow, -. Their color is in `Prop.run`.
struct Shard {packed_float3 heart;float code;};   // from Shards.cpp
static Point flung(uint v,uint i,const device Corner *corners,const device Prop *props,constant World &w,constant Shape &s,constant Material *materials,const device uint *faces,const device Shard *shards,const device half4 *strands) {
    const device Corner &c=corners[faces[v]];const device Prop &p=props[i];
    const device Shard &h=shards[v/3];
    uint code=uint(h.code);float seed=float(code>>3)+3;
    float3 heart=float3(h.heart),luck=float3(hash11(seed),hash11(seed+0.37),hash11(seed+0.71));
    // Every shard has a speed of its own, and air slows it down more or less.
    float big=max(s.extent.x,max(s.extent.y,s.extent.z)),t=p.move.y,drag=mix(0.7,3.4,luck.y),away=p.move.x*((0.35+2.3*luck.x*luck.x)*(1-exp(-t*drag))/drag+0.05*t);
    float3 way=normalize(heart-s.center.xyz+(luck-0.5)*big*0.5+1e-4),axis=normalize(luck.yzx-0.5+1e-4);
    float turn=((0.8+2.6*fract(luck.x*7.7))*(1-exp(-t*1.1))+0.30*t)*(luck.z>0.5 ? 1:-1);
    float3 at=heart+rotate(spun(w,s,p,strands,faces[v],placed(s,c))-heart,axis,turn)+way*away*big*1.25,n=rotate(upright(c),axis,turn);
    // They hang in the air for a moment, then drop to the floor and lie there.
    float up=heart.y+way.y*away*big*1.25-(s.center.y-s.extent.y)-0.02*big;
    at.y-=min(max(0.0,up),big*(0.55+0.5*luck.x)*t*t);
    Point o=cast_(w,materials,c,p,at,n);
    o.crack=half4(half3(code&1,code>>1&1,code>>2&1),half(p.move.z));
    return o;
}
vertex Point brokenCorner(uint v [[vertex_id]],uint i [[instance_id]],const device Corner *corners [[buffer(0)]],const device Prop *props [[buffer(1)]],
                          constant World &w [[buffer(2)]],constant Shape &s [[buffer(3)]],constant Material *materials [[buffer(4)]],const device uint *faces [[buffer(6)]],const device Shard *shards [[buffer(7)]],const device half4 *strands [[buffer(8)]]) {
    return flung(v,i,corners,props,w,s,materials,faces,shards,strands);
}
vertex Dark brokenShade(uint v [[vertex_id]],uint i [[instance_id]],const device Corner *corners [[buffer(0)]],const device Prop *props [[buffer(1)]],
                        constant World &w [[buffer(2)]],constant Shape &s [[buffer(3)]],constant Material *materials [[buffer(4)]],const device uint *faces [[buffer(6)]],const device Shard *shards [[buffer(7)]],const device half4 *strands [[buffer(8)]]) {
    return {w.shade*float4(flung(v,i,corners,props,w,s,materials,faces,shards,strands).at,1)};
}
static Surface described(Seen in,bool front,constant World &w,Material m,texture2d<half> base,texture2d<half> bump,texture2d<half> parts,texture2d<half> shine,thread float3 &light) {
    Surface s;
    // At the edge of a sliver a pixel's middle lies outside it, and what its
    // corners hold is stretched far past them.
    in.color=saturate(in.color);in.extra=saturate(in.extra);
    float3 up=float3(in.normal);
    s.at=in.at;s.v=normalize(w.eye.xyz-in.at);s.n=up*rsqrt(max(dot(up,up),1e-12))*(front ? 1:-1);
    s.color=float3(in.color)*float3(in.tint.rgb);s.metal=m.surface.x;s.rough=m.surface.y;s.coat=m.surface.z;s.ao=in.extra.w;
    s.skin=m.skin.rgb*float3(in.tint.rgb);s.thin=m.skin.w*in.extra.z;s.film=m.film.xy;
    // Light that travels: everything it has passed shines, and its head most.
    float along=in.extra.y,far=max(0.001,float(in.run.y)),come=smoothstep(far,-far,along-in.run.x)+in.run.z*exp(-sq((along-in.run.x)/far));
    float where=in.extra.x*(in.crack.w>0 ? 1.0:come);
    if(in.run.w>0) {
        where=mix(where,0.05+1.7*pow(1-saturate(abs(dot(s.n,s.v))),2.2),float(in.run.w));
        // A ring of light at some height: sharp in front, with a tail.
        if(in.crack.w<=0) {float d=(in.run.x-along)/in.run.y;where+=in.run.z*(d<0 ? exp(-9*d*d):exp(-0.55*d));}
    }
    light=m.glow.rgb*in.extra.x*mix(1.0,float(in.glow.w),m.glow.w)+float3(in.glow.rgb)*where;
    int maps=int(m.film.w);
    if(maps&1) s.color*=float3(base.sample(tiled,in.uv).rgb);
    if(maps&2) {
        // The map's own directions, from how the picture lies on the surface.
        float3 px=dfdx(in.at),py=dfdy(in.at);float2 ux=dfdx(in.uv),uy=dfdy(in.uv);
        float3 a=cross(py,s.n),b=cross(s.n,px),t=a*ux.x+b*uy.x,u=a*ux.y+b*uy.y;
        float k=rsqrt(max(dot(t,t),dot(u,u))+1e-20);
        float3 q=float3(bump.sample(tiled,in.uv).xyz)*2-1;
        s.n=normalize(t*k*q.x+u*k*q.y+s.n*max(q.z,0.05));
    }
    if(maps&4) {float3 q=float3(parts.sample(tiled,in.uv).rgb);s.ao*=mix(1.0,q.r,0.9);s.rough*=q.g;s.metal*=q.b;}
    if(maps&8) light+=float3(shine.sample(tiled,in.uv).rgb)*m.glow.rgb*mix(1.0,float(in.glow.w),m.glow.w);
    if(in.skin.x>0) {
        float g=in.skin.x;
        s.color=mix(s.color,float3(1.0,0.66,0.25)*(0.75+0.25*luma(s.color)),g);s.metal=mix(s.metal,1.0,g);s.rough=mix(s.rough,0.17+0.12*s.rough,g);
        s.thin*=1-g;s.coat*=1-g;light*=1-0.8*g;
    }
    // Melted things are wet.
    if(in.skin.w>0) {s.rough=mix(s.rough,0.10,0.8*in.skin.w);s.coat=max(s.coat,0.9*float(in.skin.w));}
    s.rough=clamp(s.rough,0.03,1.0);
    // Edges that turn faster than pixels would sparkle.
    float3 dx=dfdx(s.n),dy=dfdy(s.n);
    s.rough=sqrt(sqrt(min(1.0,sq(s.rough*s.rough)+min(0.18,0.5*(dot(dx,dx)+dot(dy,dy))))));
    return s;
}
fragment Painted propSurface(Seen in [[stage_in]],bool front [[front_facing]],float3 corner [[barycentric_coord]],constant World &w [[buffer(2)]],constant Material *materials [[buffer(4)]],
                             depth2d<float> shade [[texture(0)]],texture2d<half> base [[texture(1)]],texture2d<half> bump [[texture(2)]],
                             texture2d<half> parts [[texture(3)]],texture2d<half> shine [[texture(4)]],texture2d<float> mirror [[texture(5)]]) {
    Material m=materials[in.material];
    float3 light;
    Surface s=described(in,front,w,m,base,bump,parts,shine,light);
    if(m.surface.w>1.5) return finished(w,s.color+light,in.at,m.base.a*in.tint.a,0);
    float soft;
    float3 c;
    float alpha=m.base.a*in.tint.a;
    if(in.skin.y>0 && m.surface.w<0.5) {
        // Any model as clear glass, tinted by its own color.
        float g=in.skin.y,nv=saturate(abs(dot(s.n,s.v))),f=0.05+0.95*pow(1-nv,4);
        float3 own=s.color;
        float3 whole=daylight(s,w,shaded(w,shade,in.at,s.n,in.clip.xy),soft)+light;
        s.metal=0;s.color*=0.12;s.rough=0.05;s.coat=1;s.thin=0;
        float unused;
        float3 bent=refract(-s.v,s.n,0.70),through=surround(w,bent,0.12)*(0.35+0.65*own)+ambient(w,-s.n)*own*0.35;
        float3 clear=mix(through,surround(w,reflect(-s.v,s.n),0.04),f)+daylight(s,w,1,unused)+light*0.7;
        c=mix(whole,clear,g);alpha*=mix(1.0,saturate(0.30+0.60*f+0.5*luma(clear)),g);soft*=1-g;
    }else if(m.surface.w>0.5) {
        // Glass: the surroundings bent through it, and mirrored at its edges.
        float nv=saturate(abs(dot(s.n,s.v))),f=0.04+0.96*pow(1-nv,5);
        if(m.film.x>0) {
            // A skin of soap: nothing inside, and colors that run over it.
            float3 r=reflect(-s.v,s.n),color=0.5+0.5*cos(6.2831853*(m.film.y*(0.35+0.65*nv)+0.22*noise3(s.n*2.1+float3(0,w.clock.x*0.21,0))+float3(0,0.33,0.67)));
            float rim=pow(1-nv,2.6);
            float3 sheen=(surround(w,r,0.05)+ambient(w,s.n)*0.7)*(0.10+1.5*rim)*mix(float3(1),color*1.7,0.85)*float3(in.tint.rgb)+color*rim*0.16*float3(in.tint.rgb);
            s.metal=0;s.color=0;s.rough=0.06;s.coat=0;s.thin=0;
            sheen+=(daylight(s,w,1,soft)-surround(w,r,s.rough)*0.04)*0.5+light;
            alpha=saturate(0.03+0.30*rim)*in.tint.a;
            return finished(w,max(sheen,0.0)*in.tint.a/max(alpha,1e-3),in.at,alpha,0);
        }
        float3 bent=refract(-s.v,s.n,0.70),through=surround(w,bent,s.rough+0.05)*s.color+ambient(w,-s.n)*s.color*0.25;
        s.metal=0;s.color*=0.15;
        float3 top=daylight(s,w,shaded(w,shade,in.at,s.n,in.clip.xy),soft);
        c=mix(through,surround(w,reflect(-s.v,s.n),s.rough),f)+top+light;
        alpha*=saturate(0.35+0.65*f+0.6*luma(c));soft*=0.3;
    }else{
        c=daylight(s,w,shaded(w,shade,in.at,s.n,in.clip.xy),soft)+light;
        soft*=saturate(1-luma(light)*2);
        if(in.skin.w<0 && w.air.w<0.5) {
            // Polished ground made of models, in the same picture as the floor.
            float2 lean=(w.view*float4(s.n-float3(0,1,0),0)).xy;
            float blur=saturate(s.rough*1.4)*4.5,f=0.05+0.95*pow(1-saturate(dot(s.n,s.v)),5);
            float2 uv=in.clip.xy/w.eye.w+lean*float2(0.22,-0.22);
            float3 m=mirror.sample(misted,uv,level(blur)).rgb*0.6+mirror.sample(misted,uv,level(blur+1.2)).rgb*0.4;
            c-=m*in.skin.w*mix(f,1.0,0.25)*saturate(s.n.y);
        }
    }
    if(in.crack.w>0) {
        // Light in the cracks, and on the inside of the shards.
        float3 e=mix(float3(1e4),corner/max(fwidth(corner),1e-6),float3(in.crack.xyz));
        float line=exp(-sq(min(e.x,min(e.y,e.z))/1.7));
        c+=float3(in.run.xyz)*in.crack.w*(line*2.2+(front ? 0.0:0.16+0.5*pow(1-saturate(abs(dot(s.n,s.v))),2)));
    }
    if(in.skin.z>0) {
        // Dark, with every edge of its mesh drawn in light.
        float3 e=corner/max(fwidth(corner),1e-6);
        float line=1-smoothstep(0.5,1.7,min(e.x,min(e.y,e.z))),k=in.skin.z,edge=pow(1-saturate(abs(dot(s.n,s.v))),2);
        c=mix(c,c*0.03+w.wire.rgb*(0.02+line*1.5+edge*0.25),k);soft*=1-k;
    }
    return finished(w,c,in.at,alpha,soft);
}

// MARK: The world around them
struct Frame {float4 clip [[position]];float2 q;};
vertex Frame wholeFrame(uint v [[vertex_id]]) {
    float2 p=float2(v==1 ? 3:-1,v==2 ? 3:-1);
    return {float4(p,0,1),p};
}
static float3 looking(constant World &w,float2 q) {
    float3 d=float3(q/float2(w.project[0].x,w.project[1].y),-1);
    return normalize(float3(dot(w.view[0].xyz,d),dot(w.view[1].xyz,d),dot(w.view[2].xyz,d)));
}
// Stars on a sphere around everything. `px` is how wide a pixel is.
static float3 starry(constant World &w,float3 d,float px) {
    float3 c=0;
    for(int i=0;i<2;i++) {
        float size=i==0 ? 34.0:71.0;
        float3 q=d*size,cell=floor(q),luck=hash33(cell+i*31.0);
        if(luck.x<(i==0 ? 0.90:0.86)) continue;
        float3 at=cell+0.5+(luck.yzx-0.5)*0.6;
        // The nearest point of the ray to the star, which keeps every star round.
        float r=length(cross(d,at))/size*length(at)/size,near=abs(length(at)-size);
        r=length(d-normalize(at));
        float own=fract(luck.x*61.7),least=max(px*0.75,0.0011*(0.6+own)),a=exp(-sq(r/least));
        float shine=(i==0 ? 1.0:0.45)*(0.25+own*own*1.6)*sq(0.0011/least)*3;
        shine*=0.72+0.28*sin(w.stars.y*(2+floor(luck.y*5))+luck.z*6.2831853);
        c+=a*shine*smoothstep(1.0,0.5,near)*mix(float3(0.72,0.84,1.25),float3(1.25,0.95,0.80),luck.y);
    }
    return c*w.stars.x;
}
// Curtains of light. They hang in the sky like cloth: each is a winding line
// over the ground, drawn out upwards. A ray meets it at the height where it has
// come as far as the line, which a few steps find.
static float3 curtains(constant World &w,float3 d) {
    if(d.y<0.02 || d.z>-0.05) return 0;
    float t=w.veil.w,away=-d.z/(d.y+0.055),side=d.x/(d.y+0.055);
    float3 c=0;
    for(int k=0;k<3;k++) {
        float wide=0.62-0.10*k,h=(2.9+1.9*k)/away,x=0,slope=0;
        for(int i=0;i<4;i++) {
            float y=away*h;
            x=(side*h+0.42*sin(y*1.15+t)+0.20*sin(y*2.6-2*t+1.7))*wide+k*3.7;
            h=(2.9+1.9*k+0.85*sin(x*0.93+t+k)+0.40*sin(x*2.3-t+k*2.1))/away;
        }
        float high=(h-1)/1.15;
        if(high<0 || high>1.6) continue;
        // Where it turns away, more of it lies behind itself.
        slope=(0.79*cos(x*0.93+t+k)+0.92*cos(x*2.3-t+k*2.1))*side*wide/away;
        float deep=min(1/max(abs(1-slope),0.3),2.2);
        // Rays stand side by side along a curtain, and some of it is dark.
        float rays=(0.16+0.84*sq(0.5+0.5*sin(x*47+3.0*sin(x*6.1+t)+k)))*(0.62+0.38*sin(x*139+2*sin(x*17-t)));
        float lit=smoothstep(-0.35,0.8,sin(x*1.27+t*2+k*2.4)+0.35*sin(x*3.1-t));
        // Bright and sharp below, thin and long above.
        float tall=smoothstep(0.0,0.05,high)*exp(-high*2.6);
        c+=mix(w.aurora.rgb,w.veil.rgb,smoothstep(0.10,0.75,high))*rays*lit*tall*deep*(1.15-0.2*k);
    }
    return c*w.aurora.w*1.5*smoothstep(0.02,0.12,d.y);
}
static float3 moonlit(constant World &w,float3 d,float px) {
    float r=length(d-w.moon.xyz)/w.moon.w;
    float3 c=w.halo.rgb*w.halo.w*(0.10*exp(-r*0.55)+0.30*exp(-r*1.9)*step(1.0,r));
    float disc=smoothstep(1.0+px/w.moon.w*1.5,1.0,r);
    if(disc<=0 || dot(d,w.moon.xyz)<0) return dot(d,w.moon.xyz)<0 ? float3(0):c;
    float3 z=w.moon.xyz,a=normalize(cross(float3(0,1,0),z)),b=cross(z,a);
    float2 q=float2(dot(d,a),dot(d,b))/w.moon.w;
    float3 n=normalize(float3(q,sqrt(max(0.0,1-dot(q,q)))+0.02));
    float seas=smoothstep(0.42,0.62,fbm3(n*1.9+3.1)),pits=fbm3(n*7.3+9.0);
    float day=saturate(dot(n,normalize(float3(-0.45,0.35,0.95)))*1.15);
    return mix(c,w.halo.rgb*day*(1.05-0.42*seas-0.28*(pits-0.45))+w.halo.rgb*0.02,disc);
}
fragment Painted backdrop(Frame in [[stage_in]],constant World &w [[buffer(2)]]) {
    float3 d=looking(w,in.q);
    float haze=saturate(w.fog.w*18)*exp(-max(0.0,d.y)*3),px=2/(w.project[1].y*w.eye.w);
    float3 c=heaven(w,d,0.1);
    if(w.stars.z>0) c+=mix(w.top.rgb,w.aurora.rgb+w.veil.rgb,0.25)*w.stars.z*sq(saturate(fbm3(d*2.6+4.0)*1.9-0.55))*(0.6+0.8*fbm3(d*9));
    if(w.stars.x>0) c+=starry(w,d,px);
    if(w.aurora.w>0) c+=curtains(w,d);
    if(w.moon.w>0) c=length(d-w.moon.xyz)<w.moon.w ? moonlit(w,d,px):c+moonlit(w,d,px);
    Painted o;
    o.color=half4(half3(held(w,clamp(mix(c,w.fog.rgb,haze),0.0,60.0))),1);o.deep=half2(1000,0);
    return o;
}
// A disc of floor that the camera cannot see the end of.
struct Ground {float4 clip [[position]];float3 at;};
vertex Ground floorCorner(uint v [[vertex_id]],constant World &w [[buffer(2)]]) {
    float2 q=float2(v&1 ? 1:-1,v&2 ? 1:-1)*400;
    float3 at=float3(w.eye.x+q.x,w.air.z,w.eye.z+q.y);
    return {w.project*(w.view*float4(at,1)),at};
}
fragment Painted floorSurface(Ground in [[stage_in]],constant World &w [[buffer(2)]],depth2d<float> shade [[texture(0)]],texture2d<float> mirror [[texture(1)]]) {
    Surface s;
    s.at=in.at;s.v=normalize(w.eye.xyz-in.at);s.color=w.ground.rgb;s.metal=0;s.rough=w.ground.w;s.coat=0;s.ao=1;s.skin=0;s.thin=0;s.film=0;
    float far=distance(in.at,w.eye.xyz);
    // Two sheets of waves drift against each other.
    float2 slope=0;
    if(w.mirror.y>0) {
        float3 q=float3(in.at.xz*0.9+w.drift.xy,0),r=float3(in.at.zx*1.3-w.drift.yx,17);
        slope=(float2(fbm3(q),fbm3(q+31.7))+float2(fbm3(r+5.1),fbm3(r+47.3))-0.94)*0.5*w.mirror.y/(1+far*0.08);
    }
    for(int i=0;i<int(w.stars.w);i++) {
        float4 g=w.rings[i];
        float2 o=in.at.xz-g.xy;float d=length(o),wide=0.07+0.10*g.z,x=(d-g.z)/wide;
        if(abs(x)<3) slope+=o/max(d,1e-3)*g.w*sin(x*4.2)*exp(-x*x*0.9);
    }
    s.n=normalize(float3(slope.x,1,slope.y));
    float soft;
    float3 c=daylight(s,w,shaded(w,shade,in.at,s.n,in.clip.xy)*w.mirror.w,soft,true);
    // The mirror picture was drawn from under the floor, at half the size.
    float2 uv=in.clip.xy/w.eye.w+slope*float2(0.5,-1.1);
    float blur=saturate(s.rough*1.4)*4.5;
    float3 m=mirror.sample(misted,uv,level(blur)).rgb*0.6+mirror.sample(misted,uv,level(blur+1.2)).rgb*0.4;
    float f=0.05+0.95*pow(1-saturate(dot(s.n,s.v)),5);
    c+=m*w.mirror.x*mix(f,1.0,0.25);
    float out=length(in.at.xz),edge=1-smoothstep(0.6,1.0,out/max(1.0,w.mirror.z));
    if(w.bottom.w>0) {
        // Beyond the rim there is nothing, not even something to hide behind.
        edge=saturate((w.bottom.w-out)/max(1e-5,fwidth(out))+0.5);
        if(edge<=0) discard_fragment();
    }
    return finished(w,c,in.at,edge,soft);
}

// MARK: Light in the air
struct Spark {float4 at,color;};    // place + radius, light + kind: 0 glow, 1 disc, 2 star
struct Flying {float4 clip [[position]];float2 q;float3 at;half4 color [[flat]];float kind [[flat]];float sharp [[flat]];};
// How wide a point out of focus spreads, in the world at its distance.
static float spread(constant World &w,float d) {return w.lens.y*abs(d/max(0.1,w.lens.x)-1);}
vertex Flying sparkCorner(uint v [[vertex_id]],uint i [[instance_id]],const device Spark *sparks [[buffer(0)]],constant World &w [[buffer(2)]]) {
    const device Spark &s=sparks[i];
    float2 q=float2(v&1 ? 1:-1,v&2 ? 1:-1);
    float4 c=w.view*float4(s.at.xyz,1);
    float d=length(c.xyz),r=s.at.w,wide=spread(w,d);
    // Never smaller than a pixel, so far points stay calm.
    float least=-c.z/(w.project[1].y*w.eye.w*0.5)*1.1,full=sqrt(r*r+wide*wide+least*least);
    c.xy+=q*full*(s.color.w>1.5 ? 4.0:s.color.w>0.5 ? 1.0:2.6);
    Flying o;
    o.clip=w.project*c;o.q=q*(s.color.w>1.5 ? 4.0:s.color.w>0.5 ? 1.0:2.6);o.at=s.at.xyz;
    o.color=half4(half3(s.color.rgb*r*r/(full*full)),1);o.kind=s.color.w;o.sharp=saturate(wide/max(full,1e-5));
    if(w.air.w>0.5 && s.at.y<w.air.z) o.clip=float4(0,0,-1,0);
    return o;
}
static half4 sparked(Flying in,constant World &w) {
    float r=length(in.q),a;
    float disc=smoothstep(1.0,0.88,r)*(0.75+0.35*r*r);
    if(in.kind>1.5) {float2 p=abs(in.q);a=exp(-r*r*2.5)+0.5*exp(-p.y*9-p.x*1.1)+0.5*exp(-p.x*9-p.y*1.1);}
    else if(in.kind>0.5) a=disc;
    else a=mix(exp(-r*r*2.2),disc,in.sharp*in.sharp);
    float m=misty(w,in.at);
    return half4(half3(float3(in.color.rgb)*a*(1-m)),0);
}
// Points of light are out of focus on their own, by where they are and not by
// what is behind them. So the camera keeps them in a layer of their own.
struct Air {half4 light [[color(2)]];};
fragment Air sparkAir(Flying in [[stage_in]],constant World &w [[buffer(2)]]) {return {sparked(in,w)};}
fragment half4 sparkLight(Flying in [[stage_in]],constant World &w [[buffer(2)]]) {return sparked(in,w);}
struct Beam {float4 a,b,color;};    // each end + radius there, light + how fast it fades towards b
struct Shining {float4 clip [[position]];float3 at;float2 q;half4 color [[flat]];};
vertex Shining beamCorner(uint v [[vertex_id]],uint i [[instance_id]],const device Beam *beams [[buffer(0)]],constant World &w [[buffer(2)]]) {
    const device Beam &b=beams[i];
    float u=v>>1,k=(v&1) ? 1:-1;
    float3 at=mix(b.a.xyz,b.b.xyz,u),along=normalize(b.b.xyz-b.a.xyz+1e-6),side=normalize(cross(along,w.eye.xyz-at)+1e-6);
    float d=distance(at,w.eye.xyz),r=mix(b.a.w,b.b.w,u),least=d/(w.project[1].y*w.eye.w*0.5)*0.8,wide=sqrt(r*r+least*least+sq(spread(w,d)));
    at+=side*k*wide*2.4;
    Shining o;
    o.at=at;o.clip=w.project*(w.view*float4(at,1));o.q=float2(k*2.4,u);o.color=half4(half3(b.color.rgb*r/wide),half(b.color.w));
    return o;
}
static half4 beamed(Shining in,constant World &w) {
    float a=exp(-in.q.x*in.q.x*1.6)*exp(-in.q.y*float(in.color.w));
    if(w.air.w>0.5 && in.at.y<w.air.z) a=0;
    return half4(half3(float3(in.color.rgb)*a*(1-misty(w,in.at))),0);
}

fragment Air beamAir(Shining in [[stage_in]],constant World &w [[buffer(2)]]) {return {beamed(in,w)};}
fragment half4 beamLight(Shining in [[stage_in]],constant World &w [[buffer(2)]]) {return beamed(in,w);}

// MARK: The darkroom
// How many pixels of a picture are no light: not numbers, or below nothing.
// Only the checks ask.
kernel void faults(texture2d<half,access::read> in [[texture(0)]],device atomic_uint &count [[buffer(1)]],uint2 tid [[thread_position_in_grid]]) {
    half4 c=in.read(tid);
    if(any((as_type<ushort4>(c)&ushort(0x7c00))==ushort(0x7c00)) || any(c<-0.001h)) atomic_fetch_add_explicit(&count,1,memory_order_relaxed);
}
// Halves a picture. The first time, single bright pixels count for less, so
// they do not flicker.
kernel void bloomDown(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],texture2d<float> air [[texture(2)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 s=1/float2(in.get_width(),in.get_height()),uv=(float2(tid)+0.5)/float2(out.get_width(),out.get_height());
    float3 sum=0;float all=0;
    const float3 taps[13]={float3(0,0,4),float3(-1,-1,4),float3(1,-1,4),float3(-1,1,4),float3(1,1,4),
        float3(-2,0,2),float3(2,0,2),float3(0,-2,2),float3(0,2,2),float3(-2,-2,1),float3(2,-2,1),float3(-2,2,1),float3(2,2,1)};
    for(int i=0;i<13;i++) {
        float3 c=in.sample(smooth_,uv+taps[i].xy*s).rgb;
        if(u.y>0.5) c+=air.sample(smooth_,uv+taps[i].xy*s).rgb;
        float k=taps[i].z/(u.x>0.5 ? 1+luma(c):1.0);
        sum+=c*k;all+=k;
    }
    out.write(float4(min(sum/all,float3(40)),1),tid);
}
kernel void bloomUp(texture2d<float,access::write> out [[texture(0)]],texture2d<float> same [[texture(1)]],texture2d<float> lower [[texture(2)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 s=1/float2(lower.get_width(),lower.get_height()),uv=(float2(tid)+0.5)/float2(out.get_width(),out.get_height());
    float3 c=lower.sample(smooth_,uv).rgb*4;
    for(int i=0;i<4;i++) {
        float2 a=float2(i&1 ? 1:-1,i&2 ? 1:-1),b=i<2 ? float2(i*2-1,0):float2(0,i*2-5);
        c+=lower.sample(smooth_,uv+a*s).rgb+lower.sample(smooth_,uv+b*s).rgb*2;
    }
    out.write(float4(mix(same.sample(smooth_,uv).rgb,c/16,u.x),1),tid);
}
// How closed in every point is, from the distances around it, at half size.
kernel void occlude(texture2d<float,access::write> out [[texture(0)]],texture2d<float> deep [[texture(1)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 size=float2(out.get_width(),out.get_height()),uv=(float2(tid)+0.5)/size;
    float d=deep.sample(smooth_,uv).r;
    if(d>500) {out.write(1,tid);return;}
    float2 px=1/size;
    // u: how large a unit is at distance 1, reach in the world.
    float reach=clamp(u.y*u.x/d,2*px.x,0.09);
    float2 slope=float2(deep.sample(smooth_,uv+float2(px.x,0)).r-deep.sample(smooth_,uv-float2(px.x,0)).r,deep.sample(smooth_,uv+float2(0,px.y)).r-deep.sample(smooth_,uv-float2(0,px.y)).r)*0.5/px;
    slope=clamp(slope,-d*6,d*6);
    float turn=dapple(float2(tid))*6.2831853,sum=0;
    for(int i=0;i<12;i++) {
        float r=(i+0.6)/12,a=turn+i*2.3999632;
        float2 o=float2(cos(a),sin(a))*r*reach;
        float e=deep.sample(smooth_,uv+o).r,flat=d+dot(slope,o),gap=flat-e;
        sum+=saturate(gap/(u.y*0.25)-0.06)*smoothstep(u.y*2.2,u.y*0.4,gap);
    }
    out.write(float4(saturate(1-sum/12*1.5)),tid);
}
kernel void soften(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],texture2d<float> deep [[texture(2)]],uint2 tid [[thread_position_in_grid]]) {
    float2 px=1/float2(out.get_width(),out.get_height()),uv=(float2(tid)+0.5)*px;
    float d=deep.sample(smooth_,uv).r,sum=0,all=0;
    for(int y=-1;y<=2;y++) for(int x=-1;x<=2;x++) {
        float2 o=(float2(x,y)-0.5)*px;
        float k=exp(-abs(deep.sample(smooth_,uv+o).r-d)*6/max(0.3,d*0.12));
        sum+=in.sample(smooth_,uv+o).r*k;all+=k;
    }
    out.write(float4(sum/max(all,1e-4)),tid);
}
// A lens with a round opening, at half size. Alpha is how blurred a point is.
static float blurred(constant float4 &u,float d) {return clamp(u.x*abs(1-u.y/max(d,0.05)),0.0,u.z);}
kernel void defocus(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],texture2d<float> deep [[texture(2)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    // u: blur of what is far away, focus distance, most blur (all in widths of the picture)
    float2 uv=(float2(tid)+0.5)/float2(out.get_width(),out.get_height());
    float d=deep.sample(smooth_,uv).r,own=blurred(u,d);
    float3 sum=in.sample(smooth_,uv).rgb;float all=1,turn=dapple(float2(tid))*6.2831853,widest=own;
    for(int i=0;i<36;i++) {
        float r=sqrt((i+0.5)/36)*u.z,a=turn+i*2.3999632;
        float2 q=uv+float2(cos(a),sin(a))*r;
        float e=deep.sample(smooth_,q).r,c=blurred(u,e);
        // Only what is behind stays behind sharp things.
        if(e>d+0.05*d) c=min(c,own);
        float k=smoothstep(r-u.z*0.12,r+u.z*0.05,c);
        float3 l=in.sample(smooth_,q,level(0)).rgb;
        k*=1+0.6*luma(min(l,float3(6)));
        sum+=l*k;all+=k;widest=max(widest,min(c,k*c));
    }
    out.write(float4(sum/all,saturate(widest/max(u.z,1e-5)*3)),tid);
}
// Bright colors keep their hue for longer than film would, then go white.
static float3 toned(float3 c) {
    c=max(c,0.0);
    float low=min(c.r,min(c.g,c.b)),lift=low<0.08 ? low-6.25*low*low:0.04;
    c-=lift;
    float top=max(c.r,max(c.g,c.b)),from=0.76;
    if(top<from) return c;
    float d=1-from,held=1-d*d/(top+d-from);
    c*=held/top;
    return mix(c,float3(held),1-1/(0.12*(top-held)+1));
}
static float3 printed(float3 c) {return select(1.055*pow(max(c,1e-6),1/2.4)-0.055,c*12.92,c<0.0031308);}
kernel void develop(texture2d<float,access::write> out [[texture(0)]],texture2d<float> scene [[texture(1)]],texture2d<float> deep [[texture(2)]],
                    texture2d<float> bloom [[texture(3)]],texture2d<float> open [[texture(4)]],texture2d<float> soft [[texture(5)]],texture2d<float,access::read> under [[texture(6)]],
                    texture2d<float,access::read> air [[texture(7)]],constant World &w [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 uv=(float2(tid)+0.5)/float2(out.get_width(),out.get_height());
    float4 c=scene.read(tid);
    if(w.count.w>0) c.rgb*=mix(1.0,open.sample(smooth_,uv).r,deep.read(tid).g*w.count.w);
    if(w.lens.y>0) {
        // Four looks at the blurred picture even out what its few rays missed.
        float2 px=0.9/float2(soft.get_width(),soft.get_height());
        float4 b=0;
        for(int i=0;i<4;i++) b+=0.25*soft.sample(smooth_,uv+px*float2(i&1 ? 1:-1,i&2 ? 1:-1));
        c.rgb=mix(c.rgb,b.rgb,smoothstep(0.05,0.6,b.a));
    }
    c.rgb+=air.read(tid).rgb;
    float3 glow=bloom.sample(smooth_,uv).rgb;
    float2 p=uv*2-1;
    if(w.clock.w>0.5) {
        c.rgb=mix(c.rgb,glow,w.lens.z*0.22)+glow*w.lens.z*0.10;
        c.rgb*=1-w.lens.w*smoothstep(0.35,1.65,dot(p,p));
        c.rgb=printed(toned(c.rgb*w.clock.z));
        // Grain, new 24 times a second.
        c.rgb+=(dapple(float2(tid)+floor(w.clock.y*24+1e-3)*float2(37,83))-0.5)*(w.count.z*0.035+1.0/255);
        out.write(float4(saturate(c.rgb),1),tid);return;
    }
    // Over the other instruments, or as a layer that says what it hides.
    float3 mine=printed(toned((c.rgb+glow*w.lens.z*0.14)*w.clock.z)),back=under.read(tid).rgb*(1-c.a);
    float hides=saturate(c.a),down=-looking(w,float2(p.x,-p.y)).y;
    // Models drawn apart stand on one floor, which hides nothing a second time.
    if(w.drift.w>0.5 && down>1e-4) hides*=1-smoothstep(0.97,0.995,deep.read(tid).r*down/(w.eye.y-w.air.z));
    out.write(float4(saturate(mine+back*(1-0.6*mine)),w.drift.z>0.5 ? -hides:1),tid);
}
