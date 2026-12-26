#include <metal_stdlib>
using namespace metal;

// The first six instruments and the master effects. Rush is solid tubes, the
// other five are glowing lines and dots.

// ---- Rush. A note is an arch that leaves the middle and grows until it hits.
// Only one eighth of the picture is drawn: the rest are mirrors of it.
struct Arc {
    float4 when;   // age, length, first and last part on stage
    float4 shape;  // height, weight, how far the middle opens, impact
    float4 look;   // color, brightness
    float4 more;   // which arm, steps along the arch
};
struct Skin {float4 at [[position]];float3 color [[center_no_perspective]];};
vertex Skin tube(uint v [[vertex_id]],uint i [[instance_id]],constant Arc *arcs [[buffer(0)]]) {
    constant Arc &e=arcs[i];
    float a=e.when.x,d=e.when.y,w=e.shape.y,punch=e.shape.w,A=e.shape.x;
    int r=int(e.more.x);
    float q=(float(v%9)-4)*0.25,u=e.when.z+(e.when.w-e.when.z)*float(v/9)/e.more.y;
    float D=1-(a-u*d),R=540/D;
    float m=1-saturate((R-108)/432),open=e.shape.z-108;
    float X=R+open*m*m,dX=1-2*open*m/432;
    float k=saturate((R-108)/105),env=sin(k*M_PI_2_F),deriv=k<1 ? cos(k*M_PI_2_F)*M_PI_F/210:0;
    float s=sin(M_PI_F*u),y=A*s;
    float slope=((y-D*A*M_PI_F*cos(M_PI_F*u)/d)*env+R*y*deriv)/dX;
    y*=env;
    float lean=1+slope*slope;
    float rad=R*(r==0 ? 0.079:r==1 ? 0.089:0.032)*w*min(1.0,0.32+d*0.52)*sin(M_PI_2_F*saturate(min(u,1-u)*4.7))*(1+0.22*punch);
    rad=min(rad,0.76/(0.00001+abs(A*D*D*M_PI_F*M_PI_F*s/(d*d*R*pow(lean,1.5)))));
    float tip=saturate((R-108)/38);
    rad=rad*tip+(1-tip)*w*(r==2 ? 6:19)*sin(tip*M_PI_2_F);
    float dx=rad/sqrt(lean);
    float lum=e.look.w*(0.55+0.45*saturate((R-108)/210)+0.47*(1-tip))*(1+0.17*punch);
    float normal=sqrt(1-q*q),shade=0.24+0.70*normal-0.17*q;
    float spec=exp(-24*(q+0.32)*(q+0.32))*0.32+0.14*pow(abs(q),5.0);
    Skin o;
    o.color=(e.look.rgb*(lum*shade)+float3(240,249,255)*(lum*spec)+float3(7,11,18)*(1-lum))/255;
    o.at=float4((X-q*slope*dx)/270-1,1-(R*y+q*dx)/270,(R+rad*normal+(2-r)*0.01)/4096,1);
    return o;
}
fragment float4 paint(Skin s [[stage_in]]) {return float4(s.color,1);}

static float3 night(float2 p,float n) {
    float k=n/1080;
    return float3(4,7,13)+float3(12,21,32)*exp(-dot(p,p)/(290000*k*k));
}
static float3 whole(float3 c) {return floor(min(c,255.0))/255;}
static void mirror(texture2d<float,access::write> out,uint2 at,float3 c,float alpha=1) {
    uint h=out.get_width()/2;
    for(int k=0;k<4;k++) out.write(float4(c,alpha),uint2(k&1 ? h-1-at.x:h+at.x,k&2 ? h-1-at.y:h+at.y));
}
// The nearer of a point and its mirror across the diagonal, four to a pixel.
kernel void fold(texture2d<float,access::write> out [[texture(0)]],texture2d<float,access::read> skin [[texture(1)]],
                 depth2d<float,access::read> depth [[texture(2)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float3 sum=0;float there=0;
    for(uint k=0;k<4;k++) {
        uint2 p=2*tid+uint2(k&1,k>>1);
        float a=depth.read(p),b=depth.read(p.yx);
        there+=max(a,b)>0 ? 0.25:0;
        sum+=max(a,b)>0 ? skin.read(a>b ? p:p.yx).rgb*255:night(float2(p),u.x)*u.y;
    }
    // As a layer it says what the tubes hide.
    mirror(out,tid,whole(sum/4),u.z>0.5 ? -there:1);
}
kernel void sky(texture2d<float,access::write> out [[texture(0)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float3 sum=0;
    for(uint k=0;k<4;k++) sum+=night(float2(2*tid+uint2(k&1,k>>1)),u.x);
    mirror(out,tid,whole(sum/4));
}

// ---- Lines. A path is a row of short strokes. Each pixel remembers which
// path touched it last and how strongly, so a path never brightens where its
// own strokes meet, while different paths add up.
struct Voice {
    float4 place;  // cosine and sine of its turn, size, strength
    float4 shape;  // which arm, motion, phase, swing
    float4 more;   // lift, pulse, radius, weight
    float4 look;   // color, how far the stars have drifted
};
struct Stroke {
    float4 at [[position]];
    float4 ends [[flat]];   // the stroke, in pixels
    float4 wide [[flat]];   // half of each of its three widths, then its path
    float4 ink [[flat]];    // color, strength
};
constant float TAU=6.2831853;
static float2 turned(float2 p,float a) {float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
static float2 spot(constant Voice &v,int kind,int path,int i) {
    float k=v.shape.x,motion=v.shape.y,amp=v.shape.w,lift=v.more.x,radius=v.more.z;
    if(kind==1) {
        float x=float(i)/220,j=float(path/2)-4;
        float y=sin(M_PI_F*x)*(80+110*k)*(0.1+amp)*sin(TAU*(x*(k+1)+motion/TAU)+j*0.16);
        return float2(x*1080-540,path&1 ? -y:y);
    }
    if(kind==2) {
        float a=float(i)*TAU/160;
        return turned(float2(radius*(1+0.11*v.more.y)*cos(a),radius*(0.085+0.43*amp)*sin(a)),motion*(k+1)+k*TAU/3+float(path)*TAU/10);
    }
    float a=float(i)*TAU/360,j=float(path);
    return turned(float2(cos(a),sin(a))*(radius+j*7)*(1-0.64*lift+0.68*amp*cos(4*a+k*0.33+j*0.06)),motion/2);
}
static float2 corner(constant Voice &v,int path,int i) {
    float a=v.shape.y+v.shape.x*0.6+v.shape.w*0.6+float(path)*0.09,b=a*0.63+0.8,d=(v.more.z-float(path)*20)*(0.48+v.shape.w*0.39);
    float x=i&1 ? -d:d,y=i&2 ? -d:d,z=i&4 ? -d:d;
    float f=x*sin(a)+z*cos(a),depth=f*cos(b)-y*sin(b);
    return 1300/(1540-depth)*float2(x*cos(a)-z*sin(a),f*sin(b)+y*cos(b));
}
// u: size, instrument, paths in one voice, paths drawn before these
vertex Stroke pen(uint vid [[vertex_id]],uint id [[instance_id]],constant Voice *voices [[buffer(0)]],constant float4 &u [[buffer(1)]]) {
    int kind=int(u.y),paths=int(u.z),path=int(id)%paths,i=int(vid>>2);
    constant Voice &v=voices[int(id)/paths];
    float w=v.more.w,unit=v.place.z*u.x/1080,strength=0,d=0,before=0,after=0;
    float2 a,b;
    bool dot_=kind==4 || kind==6;
    if(kind==4) {
        float n=float(i/2+1),z=fract(n*0.618034+v.look.w);
        float g=n*2.39996+v.shape.y*(1-z)+v.shape.x*2,far=(22+34*v.shape.x+v.shape.w*45)/(1.06-z);
        a=b=far*float2(cos(g),sin(g));
        if(i&1) {d=z>0.64 ? w*far/23:0;strength=0.09;}
        else{d=max(0.7,w*far/59);strength=min(1.0,0.2+z*z);}
    }else if(kind==6) {
        float g=v.shape.z*TAU+float(i/2)*TAU/5;
        a=b=turned(float2(v.more.z*(1+0.11*v.more.y)*cos(g),v.more.z*(0.085+0.43*v.shape.w)*sin(g)),
                   v.shape.y*(v.shape.x+1)+v.shape.x*TAU/3+float(i/2)*TAU/10);
        d=i&1 ? 11*w:25*w;strength=i&1 ? 0.95:0.13;
    }else if(kind==5) {
        // Twelve edges: four along each axis.
        int axis=i/4,m=i%4,low=m&((1<<axis)-1),from=low|((m>>axis)<<(axis+1));
        a=corner(v,path,from);b=corner(v,path,from|(1<<axis));
        d=(path==0 ? 5:2)*w;strength=path==0 ? 0.85:0.23;before=after=1;
    }else{
        int count=kind==1 ? 220:kind==2 ? 160:360;
        a=spot(v,kind,path,i);b=spot(v,kind,path,i+1);
        bool lead=kind==1 ? path/2==4:path==0;
        d=kind==1 ? (lead ? 7:2)*w:kind==2 ? 2*w:(lead ? 5:2)*w;
        strength=kind==1 ? (lead ? 0.85:0.29):kind==2 ? 0.48:lead ? 0.8:0.28;
        // Reach round each bend, and no further, so strokes barely overlap.
        float2 along=normalize(b-a+1e-6),p=a-spot(v,kind,path,i-1),q=spot(v,kind,path,i+2)-b;
        float c0=dot(normalize(p+1e-6),along),c1=dot(normalize(q+1e-6),along);
        bool open=kind==1;
        before=open && i==0 ? 1:min(1.0,sqrt(max(0.0,1-c0)/max(1e-4,1+c0)));
        after=open && i==count-1 ? 1:min(1.0,sqrt(max(0.0,1-c1)/max(1e-4,1+c1)));
    }
    float2 place=float2(v.place.x,v.place.y)*unit;
    a=float2(a.x*place.x-a.y*place.y,a.x*place.y+a.y*place.x);b=float2(b.x*place.x-b.y*place.y,b.x*place.y+b.y*place.x);
    a=float2(u.x/2+a.x,u.x/2-a.y);b=float2(u.x/2+b.x,u.x/2-b.y);
    Stroke o;
    o.ends=float4(a,b);o.ink=float4(v.look.rgb,strength*v.place.w);
    float reach;
    if(dot_) {
        o.wide=float4(d*unit,0,0,0);reach=d>0 ? d*unit+0.71:0;before=after=1;
    }else{
        o.wide=float4(max(0.3,float3(d*2.8,d,d*0.34))*unit/2,1+fmod(u.w+float(id),2000.0));
        reach=o.wide.x+0.71;
    }
    float l=distance(a,b);
    float2 along=l>1e-5 ? (b-a)/l:float2(1,0),side=float2(-along.y,along.x);
    float2 p=(vid&1 ? b+along*reach*after:a-along*reach*before)+side*reach*(vid&2 ? 1.0:-1.0);
    o.at=float4(p.x/u.x*2-1,1-p.y/u.x*2,0,1);
    return o;
}
struct Light {half4 sum [[color(1)]];half4 last [[color(2)]];};
fragment Light glow(Stroke s [[stage_in]],half4 sum [[color(1)]],half4 last [[color(2)]]) {
    float2 a=s.ends.xy,ab=s.ends.zw-a;
    float l=dot(ab,ab),d=distance(s.at.xy,a+ab*(l>1e-9 ? saturate(dot(s.at.xy-a,ab)/l):0));
    if(s.wide.w<0.5) {
        // A dot smaller than a pixel keeps its share of light.
        float r=s.wide.x,c=saturate(r+0.5-d)*r*r/(r*r+1.0/12);
        sum.rgb+=half3(s.ink.rgb*(s.ink.a*c));
        return {sum,last};
    }
    // How much of the pixel each of the three strokes covers.
    half3 cover=half3(max(0.0,min(d+0.5,s.wide.xyz)-max(d-0.5,-s.wide.xyz)));
    half3 had=abs(float(last.w)-s.wide.w)<0.5 ? last.xyz:half3(0),now=max(had,cover);
    sum.rgb+=half3(s.ink.rgb*(s.ink.a*dot(float3(now-had),float3(0.09,1,0.65))));
    return {sum,half4(now,half(s.wide.w))};
}
vertex float4 cover(uint i [[vertex_id]]) {return float4(i==1 ? 3:-1,i==2 ? 3:-1,0,1);}
struct Sheet {half4 color [[color(0)]];};
fragment Sheet settle(half4 under [[color(0)]],half4 sum [[color(1)]]) {return {half4(saturate(under.rgb+sum.rgb),1)};}

// ---- The master effects: glow, then a turn of the whole picture.
constexpr sampler soft(coord::pixel,filter::linear,address::clamp_to_edge);
kernel void quarter(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],uint2 tid [[thread_position_in_grid]]) {
    float2 at=float2(tid)*4;
    out.write((in.sample(soft,at+float2(1,1))+in.sample(soft,at+float2(3,1))+in.sample(soft,at+float2(1,3))+in.sample(soft,at+float2(3,3)))/4,tid);
}
// u: cosine and sine of the turn over its zoom, size, strength of the glow
kernel void film(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],texture2d<float> haze [[texture(2)]],
                 constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 p=float2(tid)+0.5-u.z/2,q=float2(p.x*u.x-p.y*u.y,p.x*u.y+p.y*u.x)+u.z/2;
    float3 c=in.sample(soft,q).rgb;
    if(u.w>0) c+=haze.sample(soft,q/4).rgb*u.w;
    out.write(float4(saturate(c),1),tid);
}
