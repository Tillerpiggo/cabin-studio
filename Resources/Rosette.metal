#include <metal_stdlib>
using namespace metal;

// Gear-and-pen drawing. A figure is one wheel rolling in (or around) a ring
// with several pens in it. Pens are drawn as optical density, so ink darkens where
// threads cross, but gel ink also hides part of what is under it. That keeps the
// newest strike legible on a crowded page. `press` turns density into pigment.
struct Figure {
    float4 place;   // center.xy, scale, rotation
    float4 gear;    // ring teeth, wheel teeth (negative rolls outside), turns, outer radius
    float4 pens;    // first hole, last hole, fan between pens, pen count
    float4 nib;     // half width, density, wetness, foil
    float4 inkA;    // absorbance, copies
    float4 inkB;    // absorbance, orbit radius
    float4 draw;    // portion drawn, orbit rotation, segments, target size
};
struct Line {
    float4 position [[position]];
    float across [[center_no_perspective]];
    float half_ [[flat]];
    float4 ink [[flat]];
    float2 finish [[flat]];
};
struct Film {
    float4 density [[color(0)]];
    float4 finish [[color(1)]];
};
constant float TAU=6.28318530718;
// Share of older ink hidden by one stroke. Stored alpha is coverage times this.
constant float HIDE=0.46;
float2 turn(float2 p,float a){float s=sin(a),c=cos(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
float hash1(float n){return fract(sin(n*127.1)*43758.5453);}
float hash2(float2 p){
    float3 q=fract(float3(p.xyx)*0.1031);
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float grain(float2 p){
    float2 i=floor(p),f=p-i;
    f=f*f*(3-2*f);
    return mix(mix(hash2(i),hash2(i+float2(1,0)),f.x),mix(hash2(i+float2(0,1)),hash2(i+1),f.x),f.y);
}
vertex Line trace(uint v [[vertex_id]],uint id [[instance_id]],constant Figure &f [[buffer(0)]]) {
    int pens=int(f.pens.w),pen=int(id)%pens,copy=int(id)/pens;
    float k=pens>1 ? float(pen)/float(pens-1):0.5;
    float R=f.gear.x,r=abs(f.gear.y),d=mix(f.pens.x,f.pens.y,k)*r;
    // Pens start at different teeth, so a strike appears all the way round.
    float u=float(v/2)/f.draw.z;
    float a=TAU*(0.6180339*float(pen)+0.137*float(copy)+u*f.draw.x*f.gear.z);
    float2 p,q;
    if(f.gear.y>0) {
        float m=R-r,w=m/r;
        p=float2(m*cos(a)+d*cos(w*a),m*sin(a)-d*sin(w*a));
        q=float2(-m*sin(a)-d*w*sin(w*a),m*cos(a)-d*w*cos(w*a));
    }else{
        float m=R+r,w=m/r;
        p=float2(m*cos(a)-d*cos(w*a),m*sin(a)-d*sin(w*a));
        q=float2(-m*sin(a)+d*w*sin(w*a),m*cos(a)-d*w*cos(w*a));
    }
    float pace=length(q)/(abs(R-(f.gear.y>0 ? r:-r))+d);
    float spin=f.place.w+f.pens.z*(k-0.5);
    float g=f.place.z/f.gear.w;
    p=turn(p*g,spin);
    float2 along=turn(q/max(length(q),1e-5),spin);
    float seat=f.draw.y+TAU*float(copy)/f.inkA.w;
    p+=f.place.xy+f.inkB.w*float2(sin(seat),-cos(seat));
    // A slow pen leaves more ink. Unfinished strokes end in a point.
    float pool=clamp(pow(max(pace,0.08),-0.22),0.82,1.42);
    float open=f.draw.x<0.999 ? smoothstep(0.0,0.02,u)*smoothstep(0.0,0.05,1-u):1;
    float hw=f.nib.x*0.5*f.draw.w*pool*(0.25+0.75*open);
    float reach=hw+1.0,side=(v&1) ? 1.0:-1.0;
    p+=float2(-along.y,along.x)*side*reach*2/f.draw.w;
    Line o;
    o.position=float4(p.x,-p.y,0,1);
    o.across=side*reach;
    o.half_=hw;
    float amount=f.nib.y*open*(0.86+0.14*pool);
    o.ink=float4(mix(f.inkA.xyz,f.inkB.xyz,k),1)*amount;
    o.finish=float2(f.nib.z,f.nib.w)*min(1.0,amount);
    return o;
}
fragment Film nib(Line p [[stage_in]]) {
    float d=abs(p.across);
    float cover=saturate(min(p.half_+0.5-d,2*p.half_));
    // Wide wet strokes dry darkest at their edges.
    float rim=mix(1.0,0.80+0.42*smoothstep(0.35,1.0,d/max(p.half_,0.5)),saturate((p.half_-1.6)/2.5));
    float dome=sqrt(saturate(1-pow(d/(p.half_+0.5),2)));
    float4 ink=p.ink*cover*float4(rim,rim,rim,HIDE);
    return {ink,float4(p.finish.x*cover*dome,p.finish.y*cover,0,0.9*cover*saturate(p.ink.a))};
}

struct Speck {
    float4 position [[position]];
    float2 uv;
    float4 ink [[flat]];
    float2 seed [[flat]];
};
struct Spatter {
    float4 place;   // center.xy, reach, seed
    float4 ink;     // absorbance, density
    float4 state;   // flight, wetness, size, target size
};
vertex Speck fling(uint v [[vertex_id]],uint id [[instance_id]],constant Spatter &s [[buffer(0)]]) {
    float n=float(id)+s.place.w*41.0;
    float a=TAU*hash1(n+0.3),h=hash1(n+7.7),b=hash1(n+3.1);
    float reach=s.place.z*(0.20+0.80*sqrt(h))*s.state.x;
    float size=s.state.z*(0.12+pow(b,7.0));
    float2 out=float2(cos(a),sin(a));
    float2 uv=float2((v&1)*2.0-1.0,(v>>1)*2.0-1.0)*1.35;
    float stretch=1+0.9*hash1(n+5.0)+3*(1-s.state.x);
    float2 local=uv*size*float2(stretch,1);
    float2 p=s.place.xy+out*reach+out*local.x+float2(-out.y,out.x)*local.y;
    Speck o;
    o.position=float4(p.x,-p.y,0,1);
    o.uv=uv;o.ink=float4(s.ink.xyz,1)*s.ink.w;
    o.seed=float2(n,s.state.y);
    return o;
}
fragment Film speck(Speck p [[stage_in]]) {
    float a=atan2(p.uv.y,p.uv.x);
    float edge=1+0.09*sin(3*a+p.seed.x)+0.05*sin(7*a+p.seed.x*3);
    float d=length(p.uv)/edge,w=max(fwidth(d),1e-4);
    float cover=saturate((1-d)/w+0.5);
    float3 rim=float3(0.8+0.4*smoothstep(0.4,1.0,d));
    return {p.ink*cover*float4(rim,HIDE),float4(p.seed.y*p.ink.w*cover*sqrt(saturate(1-d*d)),0,0,0.9*cover*saturate(p.ink.w))};
}

float3 linear(float3 c){return pow(max(c,0),float3(2.2));}
kernel void press(texture2d<float,access::write> out [[texture(0)]],
                  texture2d<float> density [[texture(1)]],texture2d<float> finish [[texture(2)]],
                  texture2d<float> soak [[texture(3)]],texture2d<float,access::read> under [[texture(4)]],
                  constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    constexpr sampler sam(coord::normalized,address::clamp_to_edge,filter::linear);
    float n=u[0].y;
    float2 uv=(float2(tid)+0.5)/n,p=2*uv-1;
    // Paper stays put. The drawing takes the impact.
    float2 st=0.5+(uv-0.5)/u[0].w;
    float tooth=grain(p*330)*0.55+grain(p*145+9)*0.45;
    float cloud=grain(p*2.3+4)*0.6+grain(p*6.1)*0.4;
    float2 fiberP=turn(p,0.6)*float2(46,430);
    float fiber=smoothstep(0.80,1.0,grain(fiberP))*0.6+smoothstep(0.84,1.0,grain(turn(p,-1.1)*float2(38,390)+17))*0.5;
    float2 feather=(float2(grain(p*190+31),grain(p*190+57))-0.5)*0.0011;
    float4 D=density.sample(sam,st+feather);
    D.a/=HIDE;
    float4 F=finish.sample(sam,st);
    float3 halo=soak.sample(sam,st).rgb;

    // A crash rolls a new sheet out from the middle.
    float r=length(p),angle=atan2(p.x,-p.y);
    float reach=u[2].w,edge=r-reach*(1+0.018*sin(angle*9+2)+0.012*sin(angle*23));
    float fresh=reach>=2 ? 1.0:reach<=0 ? 0.0:saturate(0.5-edge*n*0.5);
    float3 paper=linear(mix(u[1].xyz,u[2].xyz,fresh));
    float lip=reach>0 && reach<2 ? exp(-max(0.0,edge)*42)*step(0.0,edge):0;
    paper*=1-0.30*lip;
    float dark=u[1].w;
    float relief=(tooth-0.5)*(dark>0.5 ? 0.24:0.072)+(cloud-0.5)*(dark>0.5 ? 0.20:0.045)+fiber*(dark>0.5 ? 0.18:-0.045);
    paper*=1+relief;
    paper*=1.03-0.13*smoothstep(0.35,1.5,length(p-float2(-0.22,-0.28)));

    // Graphite index ring: 96 teeth, long marks on the four beats.
    float graphite=0;
    float px=2/n;
    float ring=abs(r-0.955);
    float cell=fract(angle/TAU*96+0.5)-0.5,beat=fract(angle/TAU*4+0.5)-0.5;
    float along=abs(cell)*TAU*r/96;
    float major=abs(beat)<0.5/96 ? 1:0;
    float toothLine=saturate(1.1-along/px)*saturate((0.0065+0.0125*major-ring)/px+0.5);
    graphite=max(toothLine*(0.42+0.4*major),0.32*saturate(1.0-ring/px));
    float swept=fract(angle/TAU-u[0].x+1.0);
    float hand=(u[3].y>0) ? exp(-(1-swept)*26)*saturate(1.6-abs(r-0.955)/(px*1.2)):0;
    float2 tip=0.955*float2(sin(u[0].x*TAU),-cos(u[0].x*TAU));
    float bob=u[3].y*saturate((0.0088-length(p-tip))/px+0.5);
    graphite=max(max(graphite,hand*0.9*u[3].y),bob);
    graphite*=0.55+0.75*tooth;

    // Ink takes to the tooth of the sheet, then saturates as threads pile up.
    float uptake=0.90+0.20*tooth-0.10*fiber;
    float a=D.a*uptake;
    float limited=1.55*(1-exp(-a/1.55));
    float3 A=D.rgb/max(D.a,1e-4)*limited+halo*0.11;
    float3 col;
    if(dark<0.5) {
        col=paper*exp(-A);
        col*=1-graphite*0.55;
    }else{
        // Opaque gel ink on a dark sheet, lifted to stay luminous.
        float3 pigment=exp(-D.rgb/max(D.a,1e-4)*0.62);
        pigment=mix(float3(dot(pigment,float3(0.3,0.59,0.11))),pigment,1.18);
        pigment=max(pigment,0.02)*1.06+0.045;
        float cover=1-exp(-a*1.5);
        col=mix(paper,pigment,cover)+pigment*0.16*(1-exp(-a*0.35));
        float ha=dot(halo,float3(0.333));
        col+=exp(-halo/max(ha,1e-3)*0.8)*(1-exp(-ha*0.10))*0.30;
        col+=graphite*float3(0.20,0.21,0.23);
    }

    // Raised wet ink catches a window up and to the left.
    float2 e=float2(1.0/n,0);
    float gx=finish.sample(sam,st+e.xy).r-finish.sample(sam,st-e.xy).r;
    float gy=finish.sample(sam,st+e.yx).r-finish.sample(sam,st-e.yx).r;
    float3 normal=normalize(float3(-gx,-gy,0.85));
    float gleam=pow(saturate(dot(normal,normalize(float3(-0.46,-0.62,0.75)))),24.0);
    col+=saturate(F.r)*gleam*0.40*float3(1.0,0.97,0.92);
    // The nib also presses a shallow groove.
    float groove=density.sample(sam,st-float2(0.9,1.2)/n).a-density.sample(sam,st+float2(0.9,1.2)/n).a;
    col*=1+clamp(groove*0.10,-0.055,0.055);

    // Foil: broad bands of reflected light, broken by the paper's tooth.
    float foil=saturate(F.g*1.15);
    if(foil>0.002) {
        float sweep=0.5+0.5*sin(5.2*(p.x*0.8+p.y)+angle*2+u[0].x*TAU+(tooth-0.5)*1.8);
        float3 gold=mix(float3(0.25,0.105,0.012),float3(0.86,0.52,0.13),sweep);
        gold+=pow(sweep,9.0)*float3(0.75,0.68,0.48);
        col=mix(col,gold*(0.9+0.2*tooth),foil);
    }
    col=pow(saturate(col),float3(1/2.2));
    if(u[0].z>0.5) {
        // Other instruments sit on top of the sheet.
        float3 other=under.read(tid).rgb;
        float over=max(other.r,max(other.g,other.b));
        over=smoothstep(0.02,0.75,over);
        col=mix(col,other,over);
    }
    // Break up 8-bit steps in the soft paper shading.
    col+=(hash2(float2(tid))-0.5)/255;
    out.write(float4(col,1),tid);
}
