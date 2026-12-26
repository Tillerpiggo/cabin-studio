#include <metal_stdlib>
using namespace metal;
// Solids: twelve objects, each found by walking a ray towards its surface. An
// object lives in a ball of radius one, so a pixel only pays for the balls its
// ray enters, and a chord of small objects costs about as much as one big one.
//
// s[0] size, beat, voices, mixed      s[1] detail, thinness, look, gain
// s[2] lane color, live kick          s[4...] four rows for each voice:
//   kind, open, shut, age / center, radius / two rows of its turning matrix
constant float TAU=6.2831853;
constexpr sampler smooth(filter::linear,address::clamp_to_edge);

struct Voice {int kind;float age;float3 at;float size;float3x3 turn;};
struct Stage {float t,detail,thin,look;float3 lane;};
static Voice voice(constant float4 *s,int k) {
    constant float4 *v=s+4+4*k;
    return {int(v[0].x+0.5),v[0].w,v[1].xyz,v[1].w,float3x3(v[2].xyz,v[3].xyz,cross(v[2].xyz,v[3].xyz))};
}
static float2 turn(float2 p,float a) {float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
static float3 hue(float3 c,float a) {
    float3 k=float3(0.57735);float s=sin(a*TAU),d=cos(a*TAU);
    return max(0.0,c*d+cross(k,c)*s+k*dot(k,c)*(1-d));
}
static float3 spectrum(float x) {return 0.5+0.5*cos(TAU*(x+float3(0,0.67,0.33)));}
static float box(float3 p,float3 b,float r) {float3 q=abs(p)-b+r;return length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0)-r;}
static float melt(float a,float b,float k) {float h=max(k-abs(a-b),0.0)/k;return min(a,b)-h*h*k*0.25;}
static float ease(float x) {x=saturate(x);return x*x*(3-2*x);}
static float star(float2 p,float r,float inner) {
    float a=TAU/10,at=atan2(p.x,p.y);at=abs(fract(at/(2*a)+0.5)-0.5)*2*a;
    float2 q=length(p)*float2(sin(at),cos(at)),tip=float2(0,r),in=r*inner*float2(sin(a),cos(a)),e=in-tip,w=q-tip;
    float2 d=w-e*saturate(dot(w,e)/dot(e,e));
    return length(d)*sign(w.x*e.y-w.y*e.x)*-1;
}

// Distance to the object, and a number that runs along it for its colors.
// Repeating parts only measure their own cell. The distance to the cell wall
// keeps a ray from stepping over a larger neighbour.
__attribute__((noinline)) static float2 object(int kind,float3 q,thread const Stage &s,constant uint *path) {
    float t=s.t,thin=s.thin;
    switch(kind) {
    case 0: {
        // Bubbles sit on the corners of an icosahedron and its dual.
        float3 a=abs(q),b=q;b.xz=turn(b.xz,t*0.35);b=abs(b);
        float core=length(q)-(0.39+0.025*sin(t*1.7));
        float r=0.215*mix(1.0,thin,0.6),d0=length(a-0.71*float3(0,0.5257,0.8507))-r*(1+0.17*sin(t*2));
        float d1=length(a-0.71*float3(0.8507,0,0.5257))-r*(1+0.17*sin(t*2+2.1)),d2=length(a-0.71*float3(0.5257,0.8507,0))-r*(1+0.17*sin(t*2+4.2));
        float e=min(length(b-0.86*float3(0.5774)),min(length(b-0.86*float3(0.357,0,0.934)),min(length(b-0.86*float3(0.934,0.357,0)),length(b-0.86*float3(0,0.934,0.357)))))-0.085*thin;
        float ring=min(d0,min(d1,d2)),d=min(core,min(ring,e));
        return float2(d,(d==core ? 0.0:d==e ? 0.62:d==d0 ? 0.2:d==d1 ? 0.33:0.46)+0.12*q.y);
    }
    case 1: {
        // A torus with flutes that wind round it.
        float a=atan2(q.z,q.x);float2 v=float2(length(q.xz)-0.66,q.y);
        float b=atan2(v.y,v.x),n=round(9*s.detail),wave=n*a+3*b-t*2.4;
        return float2((length(v)-0.265-0.036*cos(wave))*0.62,a/TAU+0.10*cos(wave)+b/TAU);
    }
    case 2: {
        // Twenty-seven cubes. Each beat, two slices make a quarter turn.
        int axis=int(floor(t))%3;float w=1.5707963*ease(fract(t)*1.7);
        if(axis==1) q=q.yzx;else if(axis==2) q=q.zxy;
        const float c=0.385,half_=0.5*c;float slab=clamp(round(q.y/c),-1.0,1.0);
        q.xz=turn(q.xz,w*slab);
        float3 id=clamp(round(q/c),-1.0,1.0),l=q-id*c;
        float b=half_*min(0.95,0.86*thin),d=box(l,float3(b),0.045),way=sign(l.y);
        if(abs(slab+way)<1.5) d=min(d,max(half_-abs(l.y),0.0)+half_-b+0.004);
        return float2(d,length(id)*0.21+0.18*q.y);
    }
    case 3: {
        // Two strands turn three half turns on the way round: a trefoil.
        float a=atan2(q.z,q.x);float2 v=turn(float2(length(q.xz)-0.60,q.y),a*1.5+t*0.4);
        float side=v.x>0 ? 0.0:0.5;v.x=abs(v.x)-0.235;
        float bead=0.012*cos(a*round(24*s.detail)-t*3);
        return float2((length(v)-0.125*mix(1.0,thin,0.7)-bead)*0.62,(a/TAU)*0.5+side);
    }
    case 4: {
        // Two strands and their rungs.
        float y=q.y;q.xz=turn(q.xz,y*3.6*mix(1.0,s.detail,0.6)-t*0.9);
        float strand=length(float2(abs(q.x)-0.45,q.z))-0.105*thin,gap=0.172,ly=y-gap*round(y/gap);
        float rung=max(length(float2(ly,q.z))-0.036*thin,abs(q.x)-0.45);
        float d=melt(strand,rung,0.07);
        d=max(d,abs(y)-0.87);
        return float2(d*0.55,y*0.55+(q.x>0 ? 0.0:0.33));
    }
    case 5: {
        // A gyroid cut to a ball. It flows through itself and never closes.
        float k=5.6*s.detail;float3 p=q*k+float3(0,t*0.9,0);
        float g=dot(sin(p),cos(p.zxy))/k,shell=length(q)-0.95;
        return float2(max(abs(g)*0.62-0.035*thin,shell),length(q)*0.8+0.05*sin(t));
    }
    case 6: {
        // A Menger sponge whose windows open and close.
        float d=box(q,float3(0.575),0.0),z=1,trap=0;float3 p=q/0.575;
        float open=1.02+0.13*sin(t*1.1);int levels=s.detail>1.45 ? 4:3;
        for(int m=0;m<levels;m++) {
            float3 a=p*z*0.5;a=(a-floor(a))*2-1;z*=3;
            float3 r=abs(1-3*abs(a));
            float c=(min(max(r.x,r.y),min(max(r.y,r.z),max(r.z,r.x)))-open)/z*0.575;
            if(c>d) {d=c;trap=m+1;}
        }
        return float2(d,trap*0.17+0.22*length(q));
    }
    case 7: {
        // The Mandelbulb. Its power drifts, so its petals fold and unfold.
        float3 p=q*1.2,z=p;float dr=1,r=0,power=6.6+1.4*sin(t*0.31),trap=9;
        for(int i=0;i<5;i++) {
            r=length(z);if(r>1.6) break;
            float th=acos(clamp(z.y/max(r,1e-5),-1.0,1.0))*power+t*0.12,ph=atan2(z.z,z.x)*power,rp=pow(r,power-1);
            dr=rp*power*dr+1;z=rp*r*float3(sin(th)*cos(ph),cos(th),sin(th)*sin(ph))+p;
            trap=min(trap,length(z.xz));
        }
        return float2(0.42*log(max(r,1e-4))*r/dr/1.2,trap*0.7+0.1);
    }
    case 8: {
        // Drops that run together and pull apart.
        float d=length(q)-0.30;
        for(int i=0;i<6;i++) {
            float a=i*1.0472+t*(0.35+0.05*i),e=0.52+0.16*sin(t*1.3+i*1.7);
            float3 c=e*float3(cos(a),0.85*sin(a*1.3+i),sin(a));
            d=melt(d,length(q-c)-0.185*mix(1.0,thin,0.5),0.30);
        }
        return float2(d*0.85,0.5*q.y+0.35*length(q));
    }
    case 9: {
        // A round city. Its towers rise and fall in rings.
        float c=0.205/clamp(s.detail,0.6,1.7);float2 id=round(q.xz/c),l=q.xz-id*c;float far=length(id*c);
        const float base=-0.44,most=0.88;float b=c*0.5*min(0.93,0.84*thin);
        float wall=c*0.5-max(abs(l.x),abs(l.y)),safe=max(max(wall+c*0.5-b,0.004),q.y-base-most);
        if(far>0.86) return float2(max(safe,length(q.xz)-0.86-c*0.75),0);
        float h=0.05+(most-0.06)*0.5*pow(0.5+0.5*cos(far*7.5-t*2.1),1.6)*(1.15-0.6*far);
        float d=box(float3(l.x,q.y-base-h,l.y),float3(b,h,b),0.012);
        return float2(min(d,safe),far*0.55+(q.y-base)*0.45);
    }
    case 10: {
        // One pipe that visits every cell of a cube: Hilbert's curve.
        int n=s.detail>1.3 ? 8:4;const float wide=0.575;float c=2*wide/n;
        float3 g=(q+wide)/c,id=clamp(floor(g),0.0,float(n-1)),l=(g-id-0.5)*c;
        uint word=path[(n==8 ? 64:0)+int(id.x)+n*(int(id.y)+n*int(id.z))];
        float d=9,r=c*0.5*min(0.80,0.50*thin),run=0;
        for(int f=0;f<6;f++) if(word>>f&1) {
            float3 way=0;way[f/2]=f&1 ? -1:1;
            float along=clamp(dot(l,way),0.0,c*0.5),near=length(l-way*along)-r;
            if(near<d) {d=near;run=along/c*(uint(f)==(word>>6&7) ? 1:-1);}
        }
        float3 w=c*0.5-abs(l);
        // Only walls with a cell behind them can hide a closer pipe.
        for(int k=0;k<3;k++) {float next=id[k]+sign(l[k]);if(next>-0.5 && next<n-0.5) d=min(d,max(w[k],0.0)+c*0.5-r);}
        float out=box(q,float3(wide),0.0);
        return float2(max(min(d,9.0),out-0.02),(float(word>>9)+run)/float(n*n*n));
    }
    default: {
        // Star plates on one axle. Each lags a little behind the last.
        const float c=0.205;float k=clamp(round(q.y/c),-4.0,4.0),l=q.y-k*c;
        float a=t*0.45+k*0.42*sin(t*0.6),r=0.96*sqrt(max(0.05,1-k*k*c*c/0.92));
        float2 p=turn(q.xz,a);float flat=star(p,r,0.50+0.10*sin(t*0.8+k*0.5))+0.035,b=c*0.5*min(0.86,0.60*thin);
        float2 e=float2(flat,abs(l)-b+0.02);float d=length(max(e,0.0))+min(max(e.x,e.y),0.0)-0.02;
        if(abs(k+sign(l))<4.5) d=min(d,max(c*0.5-abs(l),0.0)+c*0.5-b);
        return float2(d*0.8,(k+4)/9+0.18*length(p));
    }
    }
}

// Two soft boxes, a horizon and a dark floor, for shiny things to reflect.
static float3 studio(float3 r,thread const Stage &s) {
    float sky=smoothstep(-0.1,0.95,r.y)*0.62,low=smoothstep(0.1,-0.8,r.y)*0.20;
    float soft=smoothstep(0.25,0.42,r.x)*smoothstep(0.90,0.72,r.x)*smoothstep(-0.55,-0.35,r.y)*smoothstep(0.80,0.6,r.y)*step(-0.4,r.z);
    float strip=smoothstep(0.12,0.03,abs(r.x+0.60))*smoothstep(-0.8,-0.5,r.y);
    float line=exp(-pow(r.y*11,2.0))*0.45;
    return sky*mix(float3(0.62,0.80,1.0),s.lane,0.35)+low*hue(s.lane,0.45)+soft*1.7+strip*1.4*mix(float3(1),hue(s.lane,0.3),0.5)+line;
}
struct Found {float far;float2 at;float3 p;};
static Found walk(int kind,float3 o,float3 d,float from,float to,int steps,float fine,thread const Stage &s,constant uint *path) {
    float x=from;
    for(int i=0;i<steps && x<to;i++) {
        float3 p=o+d*x;float2 h=object(kind,p,s,path);
        if(h.x<fine) return {x,h,p};
        x+=max(h.x,fine*0.6);
    }
    return {-1,0,0};
}
static float3 facing(int kind,float3 p,float e,thread const Stage &s,constant uint *path) {
    float2 k=float2(1,-1);
    return normalize(k.xyy*object(kind,p+k.xyy*e,s,path).x+k.yyx*object(kind,p+k.yyx*e,s,path).x+
                     k.yxy*object(kind,p+k.yxy*e,s,path).x+k.xxx*object(kind,p+k.xxx*e,s,path).x+1e-9);
}
// Three colored lamps circle the stage.
static float3 lamp(int k,float t) {
    float a=t*(0.42+0.13*k)+k*2.0944;
    return float3(1.7*cos(a),1.15*sin(a*0.8+k*1.7)+0.35,1.25+0.7*sin(a*1.1));
}
static float3 tint(thread const Stage &s,int kind,float tone) {return saturate(hue(saturate(s.lane*1.15),0.17*sin(kind*2.4)+0.15*sin(TAU*tone)));}
static float3 shine(float3 p,float3 n,float3 v,float3 c,float gloss,thread const Stage &s) {
    float3 sum=0;
    for(int k=0;k<3;k++) {
        float3 d=lamp(k,s.t)-p,l=normalize(d),glow=mix(float3(1),saturate(hue(s.lane*1.25+0.1,k*0.31)),0.62);
        float fall=2.3/(0.6+dot(d,d));
        sum+=glow*fall*(c*max(0.0,dot(n,l))+gloss*pow(max(0.0,dot(n,normalize(l+v))),70.0));
    }
    return sum;
}
// Color, and how far away it is. Nothing is met before `clear`.
static float4 look(float2 p,float px,float clear,constant float4 *u,constant uint *path) {
    Stage s={u[0].y,u[1].x,u[1].y,u[1].z,u[2].rgb};
    float3 o=float3(0,0,3.6),d=normalize(float3(p.x,-p.y,-3.6));
    float best=1e9;int hit=-1;Found found;Voice who;
    for(int k=0;k<int(u[0].z);k++) {
        Voice v=voice(u,k);if(v.size<0.004) continue;
        float3 w=o-v.at;float b=dot(w,d),c=dot(w,w)-v.size*v.size*1.12,h=b*b-c;
        if(h<=0) continue;
        h=sqrt(h);float near=max(clear,-b-h);if(near>best) continue;
        // Walk in the object's own space, where its ball has radius one.
        float3 lo=v.turn*(w/v.size),ld=v.turn*d;
        Found f=walk(v.kind,lo,ld,near/v.size,min(best,-b+h)/v.size,96,max(0.0011,0.45*px/v.size),s,path);
        if(f.far>0) {best=f.far*v.size;hit=k;found=f;who=v;}
    }
    if(hit<0) return 0;
    int kind=who.kind;
    float e=max(0.0016,0.6*px/who.size);
    float3 q=found.p,n=facing(kind,q,e,s,path),ld=who.turn*d;
    if(dot(n,ld)>0) n=normalize(n-ld*dot(n,ld)*1.02);
    float3x3 back=transpose(who.turn);
    float3 N=back*n,V=-d,P=who.at+back*(q*who.size);
    float tone=found.at.y,ao=1;
    for(int i=1;i<4;i++) {float r=0.055*i*i*0.6+0.02;ao-=(r-object(kind,q+n*r,s,path).x)*(1.9/i);}
    ao=clamp(ao,0.12,1.0);
    float face=saturate(dot(N,V)),rim=pow(1-face,3.0);
    float3 c=tint(s,kind,tone),out;
    float3 R=reflect(d,N);
    // A hit sends a flash through the object.
    float flash=exp(-who.age*5.5)*(who.age<0.02 ? who.age*50:1);
    if(s.look<0.5) {
        // Pearl: a mirror under a film a few wavelengths thick. One bounce lets
        // the parts of an object see each other.
        float3 film=spectrum(0.95*face+0.28*sin(TAU*tone)-s.t*0.045+0.15*N.y),seen;
        Found f=walk(kind,q+n*0.02,who.turn*R,0.01,1.9,34,0.006,s,path);
        if(f.far>0) {
            float3 m=facing(kind,f.p,0.004,s,path),M=back*m,c2=tint(s,kind,f.at.y);
            seen=shine(who.at+back*(f.p*who.size),M,-R,c2*0.75,1.0,s)+studio(reflect(R,M),s)*mix(c2,spectrum(0.9*saturate(-dot(M,R))+0.28*sin(TAU*f.at.y)),0.4)*0.55;
        }else{seen=studio(R,s);}
        float3 skin=mix(c,film,0.52);
        out=seen*skin*(0.52+0.75*rim)*mix(0.45,1.0,ao)+shine(P,N,V,c*0.34,1.5,s)*mix(0.5,1.0,ao)+rim*film*0.30+c*0.05;
    }else if(s.look<1.5) {
        // Neon: black glass. Light runs along the object in bands.
        float run=fract(tone*4-s.t*0.5),band=exp(-pow((run-0.5)*7,2.0)),thin=exp(-pow((fract(tone*12-s.t*0.25)-0.5)*7,2.0))*0.35;
        float3 glow=saturate(hue(saturate(s.lane*1.2+0.03),0.33*sin(TAU*(tone+0.05*s.t))));
        out=glow*(1.55*band+thin)*mix(0.55,1.0,ao)+glow*rim*1.5+studio(R,s)*(0.035+0.30*rim)+shine(P,N,V,c*0.03,0.9,s);
    }else{
        // Clay: matt, with one soft shadow and bounced color in the creases.
        float3 L=normalize(float3(-0.55,0.95,0.75)),l=who.turn*L;float shade=1,x=0.04;
        for(int i=0;i<20 && x<1.6;i++) {float h=object(kind,q+n*0.012+l*x,s,path).x;shade=min(shade,9*h/x);x+=clamp(h,0.02,0.16);if(shade<0.02) break;}
        shade=saturate(shade);shade=shade*shade*(3-2*shade);
        float3 paint=mix(c,float3(1,0.97,0.93),0.22);
        float key=max(0.0,dot(N,L))*shade,sky=0.5+0.5*N.y;
        out=paint*(1.10*key*float3(1.0,0.95,0.86)+0.34*sky*float3(0.72,0.84,1.0)*ao+0.14*(1-sky)*hue(c,0.08))+shine(P,N,V,paint*0.16,0.10,s)*ao+paint*rim*0.22*ao;
        out*=mix(paint,float3(1),0.35+0.65*ao);
    }
    out+=(c*0.55+0.25)*flash*(0.30+rim);
    // Far parts sink a little into the dark.
    out*=clamp(1+0.30*(P.z-who.at.z)/max(who.size,0.1),0.55,1.2);
    return float4(max(out,0.0),best);
}

kernel void trace(texture2d<float,access::write> out [[texture(0)]],constant float4 *u [[buffer(0)]],constant uint *path [[buffer(1)]],
                  uint2 id [[thread_position_in_grid]]) {
    float n=out.get_width();
    out.write(look((float2(id)+0.5)/n*2-1,2/n,0,u,path),id);
}
// Only pixels on an edge are worth looking at again.
kernel void polish(texture2d<float,access::write> out [[texture(0)]],texture2d<float> first [[texture(1)]],constant float4 *u [[buffer(0)]],constant uint *path [[buffer(1)]],
                   uint2 id [[thread_position_in_grid]]) {
    int n=out.get_width();float4 c=first.read(id),mine=min(c,1.0);float edge=0,clear=c.a>0 ? c.a:9;
    for(int y=-1;y<2;y++) for(int x=-1;x<2;x++) {
        if(x==0 && y==0) continue;
        float4 g=first.read(uint2(clamp(int2(id)+int2(x,y),0,n-1)));
        if(g.a>0) clear=min(clear,g.a);
        if(x*y==0) {g=abs(min(g,1.0)-mine);edge=max(edge,max(max(g.r,g.g),max(g.b,g.a)));}
    }
    c.a=mine.a;
    if(edge>0.11) {
        // These rays pass between the ones already drawn, so they start just
        // before the nearest of those ended.
        clear=clear*0.99-0.01;c=0;
        for(int k=0;k<4;k++) c+=min(look((float2(id)+float2(k==0 ? 0.375:k==1 ? 0.875:k==2 ? 0.125:0.625,k==0 ? 0.125:k==1 ? 0.375:k==2 ? 0.625:0.875))/n*2-1,2.0/n,clear,u,path),float4(4,4,4,1))*0.25;
    }
    out.write(c,id);
}
kernel void develop(texture2d<float,access::write> out [[texture(0)]],texture2d<float> scene [[texture(1)]],texture2d<float> near [[texture(2)]],texture2d<float> wide [[texture(3)]],
                    texture2d<float> under [[texture(4)]],constant float4 *u [[buffer(0)]],uint2 id [[thread_position_in_grid]]) {
    float2 q=(float2(id)+0.5)/float(out.get_width());
    float4 c=scene.sample(smooth,q);float gain=u[1].w,cover=saturate(c.a*min(1.0,gain*1.6));
    float3 light=c.rgb+max(0.0,near.sample(smooth,q).rgb-0.06)*0.20+wide.sample(smooth,q).rgb*0.26;
    light*=gain;
    // Bright light runs to white instead of clipping one channel at a time.
    float top=max(light.r,max(light.g,light.b)),roll=top<0.7 ? 1.0:(0.7+0.3*(1-exp(-(top-0.7)/0.3*0.8)))/top;
    light=light*roll+max(0.0,top-1)*0.10;
    // u[0].w: 0 alone, 1 over a picture, 2 as a layer that says what it hides.
    float3 base=u[0].w>0.5 && u[0].w<1.5 ? under.read(id).rgb*(1-cover):float3(0);
    out.write(float4(saturate(base+light),u[0].w>1.5 ? -cover:1),id);
}
