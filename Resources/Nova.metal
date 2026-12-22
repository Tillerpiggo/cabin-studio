#include <metal_stdlib>
using namespace metal;
struct Burst {
    float4 origin; // center.xy, age, seed
    float4 shape;  // scale, grain, flow, persistence
    float4 light;  // primary HDR color, intensity
    float4 optics; // variant, size, weight, reserved
};
constant float tau=6.28318530718;
float hash(uint x) {
    x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;
    return float(x)*(1.0/4294967296.0);
}
float2 rot(float2 p,float a) {
    float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}
float3 plasma(float3 base,float t) {
    float3 hot=base.r>base.b ? float3(1,.58,.18):float3(.42,.83,1);
    return mix(pow(base,float3(3.1)),hot,saturate(t*.46));
}
float radial(float age){return 1.0-exp(-age*1.35);}
float fade(float age) {return exp(-age*1.12)*(1-smoothstep(1.8,3.5,age));}

struct Spark {
    float4 p [[position]];
    float size [[point_size]];
    half3 radiance;
    half2 axis;
    half stretch;
    half soft;
};
vertex Spark stars(uint id [[vertex_id]],constant Burst &b [[buffer(0)]]) {
    uint seed=uint(b.origin.w);
    uint n=seed+id*23u;
    float t=b.origin.z+.018,flow=b.shape.z,mode=b.optics.x;
    float u=hash(n),v=hash(n+1),w=hash(n+2),f=hash(n+3);
    float k=hash(n+4);
    uint arm=seed+uint(id%117)*867u;
    float theta=hash(arm+1)*tau;
    float tilt=hash(arm+2)*1.94-.97;
    float speed=.38+hash(arm+3)*.84;
    float r=.08+u*.98;
    float scatter=.003+hash(arm+5)*.073;
    float a=theta+(v-.5)*scatter;
    float z=tilt+(w-.5)*scatter;
    bool trail=f<.057;
    bool shell=f>.76;
    bool wild=f>.58 && !shell;
    if(shell || wild){
        a=tau*v;z=2*w-1;
        speed=shell ? .86:1.23;
        r=shell ? 1+.055*(u-.5):.23+u*1.21;
    }
    if(trail){r=0.6+0.52*u;speed*=1.45;}
    if(mode==1){z*=.35;a+=2.4*flow*r+.5*t;}
    if(mode==2){z*=.55;a=round(a*12./tau)*tau/12.+.11*(v-.5);}
    float age=t*(.95+.1*k);
    float radius=radial(age)*speed*r;
    float dz=clamp(z,-1.f,1.f);
    float3 dir=float3(cos(a)*sqrt(1-dz*dz),sin(a)*sqrt(1-dz*dz),dz);
    float3 p=radius*dir;
    float bend=.069*flow*min(1.0,t*2.0);
    float3 twist=sin(p.yzx*8.-p.zxy*3.+float(seed%117)+t*1.3)+.47*sin(p.zxy*19.-p.xyz*5.+t*1.7);
    p+=bend*twist*radius;
    if(!shell && !wild){
        p+=float3(sin(age*2+v*7),cos(age*2+w*7),sin(k*7))*(.004+.023*u)*flow*t;
    }
    if(mode==1){p.xy=rot(p.xy,t*flow*1.67*(1.3-radius));p.y*=.52;p.xy=rot(p.xy,.42);}
    if(mode==2) p.y-=.16*t*t;
    float depth=clamp(1.-p.z*.48,.26,2.);
    float2 xy=p.xy/depth*b.shape.x;
    float3 color=plasma(b.light.rgb,.05+.6*hash(arm));
    if(wild || trail) color=mix(float3(1.,.056,.003),float3(1.,.77,.28),f*f+.34*u);
    if(shell) color=mix(b.light.rgb*b.light.rgb,float3(.18,.75,1),.22);
    float lum=(.06+pow(hash(n+6),10.)*8.)*(.5+.5*pow(cos(17.*age+f*78.),2.));
    if(shell)lum*=.36;
    if(trail)lum*=4.1;
    float grain=.52+.90*pow(hash(n+5),5.);
    float focus=smoothstep(.35,1.0,abs(p.z-.06));
    bool bokeh=hash(n+8)<.003;
    float blur=bokeh ? 6.+13.*k : 1.+focus*2.8;
    float streak=trail ? (3.+18.*k)*exp(-age*.76) : 1.;
    float density=b.optics.y/1080.;
    float size=grain*3.5*sqrt(b.shape.y)*density/depth;
    float4 position=float4(b.origin.xy+xy,.5,1);
    float energy=fade(t)*b.light.a*lum*min(1.f,radius*8.f);
    energy*=min(1.f,pow(size/1.6,2.f))/(blur*blur);
    if(bokeh) energy*=26.;
    float stretch=max(1.,streak/blur);
    Spark out;
    out.p=position;
    out.size=clamp(size*blur*stretch,1.65,84.);
    out.axis=half2(normalize(float2(xy.x,-xy.y)+.000001));
    out.stretch=half(stretch);
    out.radiance=half3(color*energy*b.optics.z*(1.-smoothstep(.83,1.,float(id)/b.optics.w)));
    out.soft=bokeh ? 1.h:0.h;
    return out;
}
fragment half4 spark(Spark in [[stage_in]],float2 coord [[point_coord]]) {
    half2 uv=half2(coord*2.-1.);
    half along=dot(uv,in.axis),across=dot(uv,half2(-in.axis.y,in.axis.x))*in.stretch;
    half d=along*along+across*across;
    half value=exp2(-6.h*d);
    if(in.stretch>1.h)value*=1.0h+along;
    if(in.soft>.5h)value=(.36h+.6h*smoothstep(.45h,.76h,d))*(1.h-smoothstep(.72h,1.h,d));
    return half4(in.radiance*value,0);
}

constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
constexpr sampler repeatSampler(coord::normalized, address::repeat, filter::linear);
float noise(texture3d<half> tex,float3 p) {
    return float(tex.sample(repeatSampler,p*(1.f/64.f),level(0)).r)*2.-1.;
}
float cloud(texture3d<half> tex,float3 p){
    float f=noise(tex,p);
    f+=.51*noise(tex,2.1*p.yzx+4.3);
    f+=.265*noise(tex,p.zxy*4.32);
    f+=.128*noise(tex,p*8.81+10.);
    return f;
}
// Integrate emissive, absorbing dust along a camera ray in the expanding shell.
kernel void gas(texture2d<half,access::write> target [[texture(0)]],
                texture3d<half> tex [[texture(1)]],
                constant Burst *bursts [[buffer(0)]],constant uint &count [[buffer(1)]],
                uint2 id [[thread_position_in_grid]]){
    if(id.x>=target.get_width()||id.y>=target.get_height())return;
    float2 coord=(float2(id)+.5)/float(target.get_width())*2.-1.;coord.y=-coord.y;
    float3 total=0.;
    for(uint i=0;i<count;i++){
        Burst b=bursts[i];
        float t=b.origin.z+.018;
        float2 xy=(coord-b.origin.xy)/b.shape.x;
        float d=length(xy),s=radial(t);
        float3 tint=pow(b.light.rgb,float3(2.4));
        float3 fire=float3(1.,.143,.008);
        float intensity=b.light.a*fade(t);
        float2 q=xy/(s+.012);
        if(b.optics.x==1){q=rot(q,-.42);q.y/=.54;q=rot(q,-t*1.7*b.shape.z*(1.3-length(q)));}
        if(b.optics.x==2)q.y+=.16*t*t/(s+.012);
        float r=length(q);
        if(i<6 && intensity*b.shape.x>.055 && r<1.65){
            float3 offset=float3(b.origin.w*.0031,0,t*.27);
            float3 emission=0.;
            float transmission=1.;
            float jitter=hash(id.x+id.y*701u);
            float shell=0.;
            float3 light=plasma(b.light.rgb,.15);
            for(int j=0;j<19;j++){
                float z=(float(j)+jitter-9.5)*.12;
                float3 p=float3(q*(1.+z*.23*s),z);
                float rad=length(p);
                if(rad>1.34)continue;
                float3 unit=p/max(.05,rad);
                float3 wind=p*3.7+offset+unit*.61;
                float swirl=cloud(tex,wind);
                float wisps=cloud(tex,wind*3.9+swirl*1.87-unit*(1.+t*.61));
                float billow=abs(swirl+.12*wisps);
                float surface=rad-.74+.19*swirl+.045*wisps;
                float density=exp2(-21.*abs(surface))*max(.06,.61+.74*wisps);
                float inner=exp2(-6.*rad)*(.3+billow);
                float edge=exp2(-31.*billow)*2.7;
                float3 scattering=mix(light,fire, smoothstep(.24,.61,swirl+.29*wisps+.08));
                float depthLight=(.3+1.8*max(0.,-z+.4))*smoothstep(-.88,.62,cloud(tex,unit*2.9+offset));
                emission+=transmission*(density*scattering*(.16+edge+abs(wisps)*.2)*depthLight+inner*(fire+tint*.4)*(.19+edge));
                transmission*=exp2(-density*1.7-.1*inner);
                shell+=exp2(-95.*abs(surface))*(.7+.33*wisps);
            }
            total+=(pow(max(float3(0.),emission),float3(1.3))*1.45+light*shell*.07)*intensity*smoothstep(.055,.18,intensity*b.shape.x)*smoothstep(0.,.12,t);
        }
        float flash=exp(-t*6.);
        float core=exp(-d*(24.+t*1.4))*(12.*flash+3.4);
        float halo=exp(-d*6.)*(.43*flash+.11);
        float beam=exp(-abs(xy.y)*290.-abs(xy.x)*4.8)*(.97+4.*flash);
        float2 ray=rot(xy,.76);
        beam+=.42*exp(-min(abs(ray.x),abs(ray.y))*340.-d*14.);
        float spokes=pow(abs(sin(21.*atan2(xy.y,xy.x)+r)),32.);
        beam+=.24*spokes*exp(-d*5.);
        float ring=exp2(-340.*abs(d-radial(t*1.8)*1.28))*.48*exp(-t*3.4);
        total+=intensity*((tint+.7*fire)*core+tint*(halo+beam+ring));
    }
    target.write(half4(half3(total),1),id);
}
kernel void finish(texture2d<half> grains [[texture(0)]],texture2d<half> dust [[texture(1)]],
                   texture2d<half> tight [[texture(2)]],texture2d<half> broad [[texture(3)]],
                   texture2d<half,access::read> base [[texture(4)]],texture2d<half,access::write> output [[texture(5)]],
                   uint2 id [[thread_position_in_grid]]){
    if(id.x>=output.get_width()||id.y>=output.get_height())return;
    float2 uv=(float2(id)+.5)/float(output.get_width());
    float3 radiance=float3(grains.read(id).rgb)+float3(dust.sample(linearSampler,uv).rgb);
    radiance+=float3(tight.sample(linearSampler,uv).rgb)*.26+float3(broad.sample(linearSampler,uv).rgb)*.27;
    float3 film=1.-exp(-radiance*1.68);
    film=pow(max(film,0.),float3(.80));
    float3 bg=float3(base.read(id).rgb);
    output.write(half4(half3(1.-(1.-bg)*(1.-film)),1),id);
}
