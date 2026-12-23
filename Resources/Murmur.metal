#include <metal_stdlib>
using namespace metal;
constant float tau=6.28318530718;
constant uint slices=12;

// A particle's place in a formation is worked out once and kept as 16-bit
// numbers. Everything that moves it is evaluated again for every frame.
uint mixBits(uint x) {
    x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;return x;
}
float hash(uint x) {return float(mixBits(x))*(1.0/4294967296.0);}
float2 rot(float2 p,float a) {
    float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}
float gauss(float x) {return exp(-x*x);}
// Two independent normally distributed numbers from two even ones.
float2 bell(float a,float b) {return sqrt(-2*log(max(a,1e-6)))*float2(cos(tau*b),sin(tau*b));}

float3 aizawa(float3 p) {
    return float3((p.z-.7)*p.x-3.5*p.y,3.5*p.x+(p.z-.7)*p.y,
                  .6+.95*p.z-p.z*p.z*p.z/3-(p.x*p.x+p.y*p.y)*(1+.25*p.z)+.1*p.z*p.x*p.x*p.x);
}
float3 halvorsen(float3 p) {return -1.89*p-4*p.yzx-4*p.zxy-p.yzx*p.yzx;}
float3 lorenz(float3 p) {return float3(10*(p.y-p.x),p.x*(28-p.z)-p.y,p.x*p.y-8./3*p.z);}
float3 field(uint k,float3 p) {return k==0 ? aizawa(p):k==1 ? halvorsen(p):lorenz(p);}
float3 advance(uint k,float3 p,float h) {
    float3 a=field(k,p),b=field(k,p+.5*h*a),c=field(k,p+.5*h*b),d=field(k,p+h*c);
    return p+h/6*(a+2*b+2*c+d);
}
// Particles share a few hundred orbits, so an attractor is drawn as threads.
// The last number is the place along the thread.
float4 orbit(uint k,uint id,float along) {
    uint line=id%640;
    float3 p=float3(hash(line*3+1),hash(line*3+2),hash(line*3+3))-.5;
    float h;
    if(k==0) {p=float3(.1,0,0)+p*.6;h=.012;}
    else if(k==1) {p=float3(-1.5,-1.5,1)+p*3;h=.0045;}
    else{p=float3(1,1,24)+p*12;h=.0045;}
    for(int i=0;i<420;i++) p=advance(k,p,h);
    float steps=along*620;
    int whole=int(steps);
    for(int i=0;i<whole;i++) p=advance(k,p,h);
    p=advance(k,p,h*(steps-whole));
    if(k==0) p=float3(p.x,p.z-.66,p.y)*.66;
    else if(k==1) {
        // Look down the axis of its three-fold symmetry.
        p=(p+float3(2.6))*.092;
        float3 w=float3(.57735),u=normalize(float3(1,-1,0)),v=cross(w,u);
        p=float3(dot(p,u),dot(p,v),dot(p,w));
    }else p=float3(p.x,p.z-25,p.y*.72)*.041;
    return float4(p,along);
}
kernel void gather(device short4 *out [[buffer(0)]],constant uint &form [[buffer(1)]],uint id [[thread_position_in_grid]]) {
    uint n=id*11u+7919u;
    float a=hash(n),b=hash(n+1),c=hash(n+2),d=hash(n+3),e=hash(n+4),f=hash(n+5);
    float2 g=bell(a,b),h=bell(c,d);
    float3 p=0;float s=a;
    if(form==0) { // galaxy: bulge, two bright arms, two faint ones, dust between
        if(f<.17) {p=float3(g.x,h.x*.62,g.y)*.10*(.35+.9*e);s=.02+.2*length(p);}
        else{
            float r=.1+1.08*pow(e,.72);
            float arm=c<.72 ? floor(d*2)*.5:floor(d*2)*.5+.25;
            float spread=f>.84 ? 9:(.11+.17*(1-r))*(1+.45*sin(r*31+tau*arm*3))*(c<.72 ? 1:1.7);
            float angle=tau*arm+3.1*log(r/.1)+g.x*spread;
            p=float3(cos(angle)*r,g.y*(.016+.05*exp(-r*5)),sin(angle)*r);
            s=.12+.8*r;
        }
    }else if(form==1) { // planet: latitude threads, a glowing heart and rings
        if(f<.60) {
            float y=1-2*(floor(a*92)+.5+.10*g.x)/92,t=tau*b;
            float swell=1+.022*sin(9*y+3*t)+.016*sin(17*y-5*t);
            y=clamp(y,-1.f,1.f);
            p=float3(sqrt(1-y*y)*cos(t),y,sqrt(1-y*y)*sin(t))*.60*swell;s=.5+.5*y;
        }else if(f<.68) {p=float3(g,h.x)*.11;s=.05;}
        else{
            float r=.80+.46*(floor(a*34)+.22*c)/34,t=tau*b;
            if(abs(r-1.045)<.022) r+=.05;
            p=float3(cos(t)*r,.004*h.x,sin(t)*r);s=.35+.65*(r-.8)/.46;
        }
    }else if(form==2) { // trefoil knot wound from thirty strands
        float u=tau*a,k=floor(b*30)/30*tau+u*5;
        #define KNOT(u) (float3((2+cos(3*(u)))*cos(2*(u)),(2+cos(3*(u)))*sin(2*(u)),-1.5*sin(3*(u)))*.325)
        float3 o=KNOT(u),t=normalize(KNOT(u+.01)-KNOT(u-.01)),x=normalize(cross(t,float3(.01,.02,1))),y=cross(t,x);
        float w=.165*(c<.88 ? 1:sqrt(d))+.004*g.x;
        p=o+(x*cos(k)+y*sin(k))*w;s=a;
    }else if(form==3) {
        float4 q=orbit(0,id,a);p=q.xyz+.0035*float3(g,h.x);s=q.w;
    }else if(form==4) { // lotus: rings of petals, the inner ones standing up
        float ring=min(5.f,floor(pow(b,.62)*6)),k=ring/5,petals=ring<2 ? 5:ring<4 ? 8:11;
        float t=tau*(floor(c*840)+.12*g.x)/840,q=pow(a,.48);
        float edge=pow(abs(cos(petals*.5*t+ring*.9)),.55);
        float reach=(.42+.72*k)*(.24+.76*edge)*q;
        float lift=mix(1.32,.10,k)-.62*q*q*(1-k)+.25*(1-edge)*q;
        p=float3(cos(t)*cos(lift)*reach,sin(lift)*reach-.24+.05*sin(q*3),sin(t)*cos(lift)*reach);
        s=.12+.8*q*(.6+.4*k);
        if(f<.03) {p=float3(g.x,abs(h.x)*1.6-2.2,g.y)*.075;s=.98;}
    }else if(form==5) {
        float4 q=orbit(1,id,a);p=q.xyz+.0035*float3(g,h.x);s=q.w;
    }else if(form==6) { // double helix with rungs
        float x=2*a-1,t=x*tau*1.35;
        float3 u=float3(0,cos(t),sin(t))*.36;
        if(f<.74) {
            float k=floor(b*14)/14*tau+x*26,side=c<.5 ? 1:-1;
            p=float3(x*1.22,0,0)+side*u+float3(.35*sin(k),cos(k),sin(k)*.8)*.062*(d<.8 ? 1:e);s=side>0 ? .1+.35*a:.6+.35*a;
        }else if(f<.94) {
            x=(floor(a*30)+.5+.035*g.x)/15-1;t=x*tau*1.35;
            p=float3(x*1.22,(2*b-1)*.36*cos(t)+.006*h.x,(2*b-1)*.36*sin(t)+.006*h.y);s=b;
        }else{p=float3(x*1.35,g*.30);s=.5;}
    }else{
        float4 q=orbit(2,id,a);p=q.xyz+.0035*float3(g,h.x);s=q.w;
    }
    out[id]=short4(round(clamp(float4(p*.5,s*2-1),-1.f,1.f)*32767));
}

struct Pose {
    float4 x,y,z;   // rows of the turn; w: vortex, split, flick
    float4 d;       // silk, halo, scatter, swell
    float4 e;       // ember, flash, flow phase, thump
};
struct Sky {
    float4 frame;   // particles, pixels, grain, brightness
    float4 body;    // size, looseness, longest wake, frame length in beats
    float4 deep,tone,partner,hot; // colors; deep.w is the palette
    float4 count;   // kicks, glints, comets, moves
    float4 stage;   // first formation, mixed, stride of a formation, seed of the slices
    float4 kick[4],glint[4],comet[4]; // age, strength, seed
    float4 move[6]; // age, length, formation, strength
    Pose pose[slices];
};
struct Mote {
    float4 at [[position]];
    float size [[point_size]];
    half3 light;
    half open;
};
// Divergence-free, so it stirs the swarm without ever piling it up.
float3 stir(float3 p,float t) {
    return float3(sin(p.z+t)+cos(p.y-t),sin(p.x-t)+cos(p.z+t),sin(p.y+t)+cos(p.x+t));
}
float3 palette(constant Sky &u,float s,float r) {
    if(u.deep.w>1.5) return mix(u.tone.rgb,float3(1),.62+.3*s);
    if(u.deep.w>.5) {
        float3 c=.5+.5*cos(tau*(s*.86+u.partner.w+float3(0,.34,.67)));
        return mix(c*c*1.5,u.tone.rgb,.12);
    }
    float3 c=mix(u.tone.rgb,u.partner.rgb,smoothstep(.12,.92,s));
    return mix(c,u.deep.rgb*1.6,.55*smoothstep(.45,1.25,r));
}
vertex Mote fly(uint id [[vertex_id]],constant Sky &u [[buffer(0)]],device const short4 *place [[buffer(1)]]) {
    uint n=id*9u+104729u;
    float a=hash(n),b=hash(n+1),c=hash(n+2),d=hash(n+3),e=hash(n+4),f=hash(n+5);
    // Every particle is seen at its own instant. Most fall within one frame,
    // which blurs fast motion, and the rest trail behind as a wake.
    bool wake=f<.26;
    float lag=wake ? u.body.z*a*a:u.body.w*a;
    float k=sqrt(lag/u.body.z)*float(slices-1);
    uint i=min(uint(k),slices-2);
    constant Pose &p0=u.pose[i],&p1=u.pose[i+1];
    k-=i;
    float4 rx=mix(p0.x,p1.x,k),ry=mix(p0.y,p1.y,k),rz=mix(p0.z,p1.z,k),q=mix(p0.d,p1.d,k),w=mix(p0.e,p1.e,k);
    uint stride=uint(u.stage.z);

    float4 now=float4(place[uint(u.stage.x)*stride+id])/32767;
    float3 p=now.xyz*2;float s=now.w*.5+.5,loose=0,heat=0;
    for(int j=0;j<int(u.count.w);j++) {
        float4 m=u.move[j];
        float age=m.x-lag;
        if(age<=0) continue;
        float4 to=float4(place[uint(m.z)*stride+id])/32767;
        // The shape unravels along its own length.
        float wait=(.55*s+.45*b)*.42;
        float x=saturate((age/m.y-wait)/(1-.42)),go=1-pow(1-x,3.4);
        go=mix(go,x*x*(3-2*x),.35);
        float air=4*x*(1-x);
        p=mix(p,to.xyz*2,go);
        s=mix(s,to.w*.5+.5,go);
        loose=max(loose,air*m.w);
    }
    float r=length(p);
    float3 out=p/max(r,.02);
    for(int j=0;j<int(u.count.x);j++) {
        float age=u.kick[j].x-lag,v=u.kick[j].y;
        if(age<=0) continue;
        float front=1.75*(1-exp(-1.9*age)),g=gauss((r-front)/.17);
        p+=out*v*(.34*g*exp(-1.1*age)*(.55+.9*c));
        heat+=v*g*exp(-1.5*age);
    }
    p*=q.w;
    // Curling currents. Each particle rides them by a different amount, so
    // edges fray into silk while the heart of the shape holds.
    float ride=(.25+1.5*c*c),amount=(u.body.y+.34*q.x+.17*loose)*ride;
    float3 flow=stir(p*2.2,w.z);
    flow+=.55*stir(p.yzx*4.7+flow*.7,-w.z);
    flow+=.28*stir(p.zxy*10.3+flow,w.z*2);
    p+=flow*amount*.36;
    float turn=rx.w*exp(-1.1*length(p.xz))*2.1;
    p.xz=rot(p.xz,turn);
    p.y*=1+.24*abs(rx.w);
    if(d<.62) {
        float ring=float(id%3u),t=atan2(p.z,p.x)+w.z*(ring==1 ? -1:1);
        float3 o=float3(cos(t),.018*(b-.5),sin(t))*(.98+.14*ring+.02*(e-.5));
        o.xy=rot(o.xy,(ring-1)*1.05);
        p=mix(p,o,saturate(q.y*(1.15-.3*b)));
    }
    float side=p.x/(abs(p.x)+.05);
    p.x+=side*.42*ry.w;
    p.yz=rot(p.yz,side*ry.w*.9);
    uint jet=(id%1153u)*13u+401u;
    // The burst starts from the middle, so every jet draws a clean streak.
    float thin=.012+.05*hash(jet+3),z0=2*hash(jet)-1+thin*(a-.5),t0=tau*hash(jet+1)+thin*(b-.5);
    z0=clamp(z0,-1.f,1.f);
    float3 anywhere=float3(sqrt(1-z0*z0)*float2(cos(t0),sin(t0)),z0);
    float throwing=.10+1.25*pow(hash(jet+2),1.8f);
    p*=1-.86*smoothstep(0.,.62,q.z);
    p+=q.z*anywhere*throwing*(.30+1.25*e);
    p=float3(dot(rx.xyz,p),dot(ry.xyz,p),dot(rz.xyz,p));
    float band=floor((p.y+3)*8.5);
    p.x+=rz.w*.34*(hash(uint(band)*77u+uint(u.stage.w))*2-1);

    float away=3.3-p.z,near=3.3/max(away,.4);
    float2 xy=p.xy*near*u.body.x*.80;
    float px=u.frame.y/1080;
    float soft=abs(p.z-.12);
    bool lens=d>.9972;
    float size=(1.15+1.15*e*e)*sqrt(u.frame.z)*near;
    float blur=size+1.5*soft*soft+(lens ? 5+13*e:0);
    float shine=.34+5.6*pow(b,11.f);
    float3 color=palette(u,s,r);
    color=mix(color,u.hot.rgb,saturate(.72*heat+.18*pow(b,14.f)));
    float3 gold=mix(float3(1,.21,.02),float3(1,.80,.36),saturate(.2+.8*s+.3*c-.2*r));
    color=mix(color,gold,saturate(w.x*(1.35-.5*c)));
    shine*=1+2.6*heat+1.15*w.y;
    for(int j=0;j<int(u.count.y);j++) {
        float4 g=u.glint[j];
        if(hash(id*5u+uint(g.z)*193u)<.022) {
            float age=max(0.f,g.x-lag*.2);
            float spark=g.y*exp(-4.6*age);
            shine+=34*spark;blur+=1.3*spark;color=mix(color,float3(1),.55*spark);
        }
    }
    for(int j=0;j<int(u.count.z);j++) {
        float4 g=u.comet[j];
        float x=g.x*.62-s;
        float tail=x>0 ? exp(-x*11)*smoothstep(0.,.012,x):0;
        tail*=g.y*(1-smoothstep(1.2,2.,g.x));
        shine+=9*tail;color=mix(color,u.hot.rgb,.6*tail);
    }
    float haze=mix(.42,1.12,smoothstep(-1.1,.9,p.z));
    float open=wake ? pow(1-a,1.5)*.62:1;
    float energy=.150*shine*haze*open*u.frame.w*size*size/(blur*blur)*sqrt(u.frame.z)*(lens ? 9:1);
    // A swarm spread thin over the stage keeps some of its light.
    energy*=(1+1.1*q.z)*mix(1.f,.16+.84*smoothstep(.05,.90,length(p)),saturate(1.5*q.z));
    float shown=blur*px;
    Mote m;
    m.at=away<.45 ? float4(3,3,0,1):float4(xy,.5,1);
    m.size=clamp(shown*2,1.7,64.);
    energy*=min(1.f,shown*shown*4/(m.size*m.size));
    m.light=half3(min(color*color*energy,float3(60)));
    m.open=lens ? 1:0;
    return m;
}
fragment half4 mote(Mote m [[stage_in]],float2 at [[point_coord]]) {
    float2 q=at*2-1;
    half d=half(dot(q,q));
    half v=exp2(-5.2h*d)*(1.h-smoothstep(.8h,1.h,d));
    if(m.open>.5h) v=(.30h+.55h*smoothstep(.45h,.8h,d))*(1.h-smoothstep(.82h,1.h,d));
    return half4(m.light*v,0);
}

constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
kernel void expose(texture2d<half,access::write> out [[texture(0)]],texture2d<half> swarm [[texture(1)]],
                   texture2d<half> near [[texture(2)]],texture2d<half> far [[texture(3)]],
                   texture2d<half,access::read> under [[texture(4)]],constant Sky &u [[buffer(0)]],
                   uint2 id [[thread_position_in_grid]]) {
    if(id.x>=out.get_width()||id.y>=out.get_height()) return;
    float2 uv=(float2(id)+.5)/float(out.get_width()),c=uv*2-1;
    float3 wide=float3(far.sample(linearSampler,uv).rgb);
    float3 light=float3(swarm.read(id).rgb)+.34*float3(near.sample(linearSampler,uv).rgb)+.42*wide;
    float flash=u.pose[0].e.y;
    // The air around the swarm catches its color.
    if(u.stage.y<.5) light+=(u.deep.rgb*u.deep.rgb+.35*u.tone.rgb*u.tone.rgb)*.030*(1+1.4*flash)*exp(-1.9*dot(c,c))*u.frame.w;
    float3 film=1-exp(-light*1.55);
    // Let the brightest places turn white instead of clipping to pure hues.
    float peak=max(light.r,max(light.g,light.b));
    film=mix(film,float3(1),.55*smoothstep(1.6,9.,peak));
    film=pow(max(film,0.f),float3(.74));
    // A grain finer than one level hides the steps in dark gradients.
    film+=(hash(id.x*1973u+id.y*9277u)-.5)/255*step(.002,peak);
    if(u.stage.y>.5) film=1-(1-float3(under.read(id).rgb))*(1-saturate(film));
    out.write(half4(half3(saturate(film)),1),id);
}
