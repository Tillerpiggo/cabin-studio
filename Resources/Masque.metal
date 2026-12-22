#include <metal_stdlib>
using namespace metal;

// Masque restyles a finished picture under masks that dance. A pattern says
// which points it covers and where in the picture those points look, so the
// cells carry the picture along. An ink then recolors what is covered.
// Layers of the same ink cancel where they overlap, as in op art.
// The uniforms are laid out in MasqueFrame, in Masque.swift.
constexpr sampler film(filter::linear,mip_filter::linear,address::mirrored_repeat);
constant float TAU=6.2831853;

struct Layer {
    float4 what; // pattern, ink, strength, step number
    float4 move; // progress through the step, kick, detail, carry
    float4 door; // drift, opening, closing, kind of entrance
    float4 more; // palette, whether a cut is on, seed, spare
};
struct Cell {bool on;float2 at;float zoom,shade;};

static uint mixbits(uint x) {x^=x>>16;x*=0x7feb352du;x^=x>>15;x*=0x846ca68bu;return x^(x>>16);}
static float chance(int a,int b,int c) {
    return float(mixbits(uint(a)*0x9e3779b9u+mixbits(uint(b)*0x85ebca6bu+mixbits(uint(c)+0x2545f491u)))>>8)/16777216.0;
}
static float2 turn(float2 p,float a) {float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
static float fold(float a,float b) {return a-b*floor(a/b);}
static bool odd(float a) {return fold(floor(a),2)>0.5;}

// Every move leaves on the beat, overshoots and is home before the next one.
// A delay lets a move run across the stage as a wave.
static float hop(float x,float delay,float kick) {
    float u=saturate((x-delay)/(1-delay));
    return 1-exp(-7*u)*cos(9*u*min(kick,1.6))*(1-u*u);
}
// Left, home, right, home: the pendulum under several patterns.
static float swing(float n,float h) {return mix(sin((n-1)*TAU/4),sin(n*TAU/4),h);}

static Cell pattern(float2 p,constant Layer &l) {
    int kind=int(l.what.x);
    float n=l.what.w,x=l.move.x,kick=l.move.y,carry=l.move.w,drift=l.door.x;
    float k=exp2((l.move.z-1)*1.1),pump=kick*exp(-5*x);
    float r=max(length(p),1e-4),a=atan2(p.y,p.x);
    Cell c;c.on=false;c.at=p;c.zoom=1;c.shade=1;
    switch(kind) {
    case 0: // Cut. The whole frame, with a punch in.
        c.on=l.more.y>0.5;c.at=p*(1-0.14*carry*pump);
        break;
    case 1: { // Pinwheel. Sunbursts in rings that tick against each other.
        float band=floor(log2(r)*1.7+20),way=odd(band) ? 1:-1;
        float s=n-1+hop(x,min(0.45,r*0.32),kick),count=max(2.0,round(6*k));
        c.on=!odd(2*(a/TAU*count+way*(s*0.5+drift*0.12)));
        c.at=turn(p,way*carry*0.42);
        break;
    }
    case 2: { // Vega. A checkerboard that swells and caves in, after Vasarely.
        float h=hop(x,0,kick),now=odd(n) ? 0.6:7,was=odd(n) ? 7:0.6;
        float2 heart=0.20*float2(swing(n,h),swing(n+1,h)),d=p-heart;
        float lift=max(-0.7,mix(was,now,h)),t=max(0.0,1-dot(d,d)/1.21);
        float g=1/sqrt(1+lift*t);
        float2 q=(heart+d*g)*4*k+float2(n-1+h+drift*0.2,0);
        c.on=odd(floor(q.x)+floor(q.y));
        c.at=heart+d*mix(1.0,g,min(1.2,carry));
        break;
    }
    case 3: { // Current. Riley's stripes, thrown from side to side.
        float s=n-1+hop(x,0.35*abs(p.y),kick);
        float wave=sin(p.y*(5.5+1.8*cos(p.y*1.7))+s*TAU/2),reach=0.17+0.10*pump;
        c.on=odd(2*(p.x*4.2*k+reach*wave*4.2*k+drift*0.15));
        c.at=p+float2(reach*wave*carry,0);
        break;
    }
    case 4: { // Moire. Two sets of rings whose centers circle each other.
        float s=n-1+hop(x,0,kick),way=s*TAU/8+drift*0.1;
        float2 off=(0.15+0.12*pump)*float2(cos(way),sin(way));
        float one=length(p-off),two=length(p+off),f=5.5*k;
        c.on=odd(2*(one*f-s*0.5)) != odd(2*(two*f-s*0.5));
        c.at=p-carry*0.10*(p-off)/max(one,0.05);
        break;
    }
    case 5: { // Starburst. Nested stars step outward, points springing open.
        float h=hop(x,min(0.4,r*0.3),kick),s=n-1+h;
        float points=l.move.z>1.35 ? 12:l.move.z<0.6 ? 5:8;
        float spoke=fold((a+0.30*swing(n,h)+drift*0.05)/TAU*points,1),tip=abs(spoke-0.5)*4-1;
        float rad=r/(1+(0.24+0.20*pump)*tip);
        c.on=odd(2*(log2(rad)*0.9*sqrt(k)-s*0.5));
        c.at=p*(1-0.28*carry);c.zoom=0.8;
        break;
    }
    case 6: { // Gallery. A checkerboard on Escher's logarithmic spiral. Every
        // other cell is a window with the whole stage in it.
        float s=n-1+hop(x,0,kick),A=2*max(1.0,round(2.5*k)),B=2;
        float lg=log(r);
        float2 q=float2(A*a+B*lg,B*a-A*lg)/TAU+float2(0,s+drift*0.1);
        c.on=odd(floor(q.x)+floor(q.y));
        float2 window=fract(q)*2-1;
        float m=min(1.0,carry);
        c.at=mix(p,window,m);c.zoom=mix(1.0,2*length(float2(A,B))/(TAU*r),m);
        break;
    }
    case 7: { // Maze. Truchet tiles turn a quarter, in a wave from the middle.
        float f=2.5*k;
        float2 g=p*f,cell=floor(g),q=fract(g)-0.5;
        int i=int(cell.x),j=int(cell.y);
        float s=n-1+hop(x,min(0.55,length(cell+0.5)/f*0.38),kick),way=odd(cell.x+cell.y) ? 1:-1;
        float2 t=turn(q,way*s*TAU/4+floor(chance(i,j,int(l.more.z))*4)*TAU/4);
        float d=min(abs(length(t+0.5)-0.5),abs(length(t-0.5)-0.5));
        c.on=d<0.165+0.07*pump;
        c.at=(cell+0.5+turn(q,way*0.6*carry))/f;
        break;
    }
    case 8: { // Barcode. Ikeda's test pattern, mirrored about the middle.
        float rows=2*max(2.0,round(4*k)),y=(p.y*0.5+0.5)*rows;
        int row=int(floor(y)),page=int(floor((n+0.5)/4));
        float speed=1+floor(chance(row,page,3)*5),way=chance(row,page,5)<0.5 ? -1:1;
        float s=n-1+hop(x,0.4*chance(row,int(n),7),kick);
        float f=3*exp2(floor(chance(row,page,9)*4.5));
        float bar=floor(abs(p.x)*f-way*(s*speed+drift));
        c.on=chance(int(bar),row,page+11)<0.5;
        c.at=p+float2((chance(int(bar),row,17)-0.5)*0.35*carry*sign(p.x),0);
        break;
    }
    case 9: { // Circle limit. A hyperbolic tiling that leans round the clock.
        float s=n-1+hop(x,0,kick),way=s*TAU/4;
        float sides=l.move.z<0.7 ? 5:l.move.z<1.4 ? 6:8,corner=4;
        float sn=sin(TAU/2/sides),cs=cos(TAU/2/corner),w=sqrt(cs*cs-sn*sn),mid=cs/w,rad=sn/w,wedge=TAU/2/sides;
        float2 z=turn(p/0.98,drift*0.12);
        bool flip=false;float scale=1,l2=dot(z,z);
        if(l2>1) {z/=l2;scale/=l2;flip=true;}
        z*=0.9995;
        // Lean toward one side of the disk without breaking the tiling.
        float2 lean=0.40*float2(cos(way),sin(way)),below=float2(1+dot(lean,z),lean.x*z.y-lean.y*z.x),above=z+lean;
        float size=dot(below,below);
        z=float2(dot(above,below),above.y*below.x-above.x*below.y)/size;
        scale*=(1-dot(lean,lean))/size;
        for(int i=0;i<18;i++) {
            float t=atan2(z.y,z.x),index=floor(t/wedge),len=length(z);
            t-=index*wedge;
            if(odd(index)) {t=wedge-t;flip=!flip;}
            z=len*float2(cos(t),sin(t));
            float2 d=z-float2(mid,0);float dd=dot(d,d);
            if(dd>=rad*rad) break;
            float inv=rad*rad/dd;
            z=float2(mid,0)+d*inv;scale*=inv;flip=!flip;
        }
        c.on=flip;
        float m=min(1.0,carry);
        c.at=mix(p,z*1.9-float2(0.35,0.25),m);c.zoom=mix(1.0,scale*1.9,m);
        break;
    }
    case 10: { // Cubes. Tumbling blocks that turn inside out on every step.
        float f=2.1*k;
        float2 g=p*f,size=float2(1,1.7320508),half_=size*0.5;
        float2 one=g-size*floor(g/size)-half_,two=g-half_-size*floor((g-half_)/size)-half_;
        float2 q=dot(one,one)<dot(two,two) ? one:two,id=g-q;
        float s=n-1+hop(x,min(0.5,length(id)/f*0.36),kick);
        float t=(atan2(q.y,q.x)+TAU/4)/TAU*3+s*0.5;
        float face=fold(floor(t),3),middle=(floor(t)+0.5-s*0.5)/3*TAU-TAU/4;
        c.on=face<1.5;c.shade=face<0.5 ? 1:0.52;
        c.at=p+carry*0.16*float2(cos(middle),sin(middle));
        break;
    }
    default: { // Quasicrystal. Seven waves that never repeat.
        float s=n-1+hop(x,min(0.4,r*0.3),kick),sum=0,f=19*k;
        float2 push=0;
        for(int i=0;i<7;i++) {
            float way=float(i)*TAU/7+drift*0.04;
            float2 d=float2(cos(way),sin(way));
            float w=dot(p,d)*f+s*TAU/4;
            sum+=cos(w);push-=sin(w)*d;
        }
        c.on=sum>0.30-1.6*pump;
        c.at=p+push*0.035*carry;
        break;
    }
    }
    return c;
}

// The way a layer comes in, and leaves by the same way.
static bool inside(float2 p,constant Layer &l) {
    int door=int(l.door.w),seed=int(l.more.z);
    float open=l.door.y,shut=l.door.z,t=0;
    float2 way=seed%4==0 ? float2(1,0):seed%4==1 ? float2(0,1):seed%4==2 ? float2(-1,0):float2(0,-1);
    if(door==1) t=length(p)/1.4143;
    else if(door==2) t=dot(p,way)*0.5+0.5;
    else if(door==3) t=fract((dot(p,way)*0.5+0.5)*8);
    else if(door==4) t=fract(atan2(dot(p,float2(-way.y,way.x)),dot(p,way))/TAU+1);
    else return true;
    return t<=open && t>=shut;
}

// Dark, middle and light. The darks carry color, so a mask still reads where
// the stage is black. Four palettes to a set, one for each beat of the bar.
constant uint inks[60]={
    0x1b2a8f,0xff4f5e,0xfff2d8, 0x006d5b,0xff8fb1,0xfff6e0, 0xc8102e,0xffb400,0xfff8e1, 0x3d2b8c,0x18c4a6,0xfde74c, // Riso
    0x3a00d8,0xff00a8,0xeaff00, 0x003d2a,0x00f58a,0xf4ff61, 0x5b00a3,0xff5e00,0x00ffe0, 0x001ee0,0x00d5ff,0xffffff, // Acid
    0x2b0a3d,0xc2185b,0xffb27a, 0x06304a,0x1f9a9e,0xf5e6c8, 0x4a0f22,0xe2543a,0xffe0a3, 0x141a5c,0x6d5ae6,0xffc6e0, // Dusk
    0xe63312,0x1a1a1a,0xfff7ea, 0x0047ba,0xf7f3e8,0x111111, 0xf5b700,0x111111,0xffffff, 0x111111,0xe63312,0xf7f3e8, // Bauhaus
    0x0b0f14,0x6b7b8c,0xffffff, 0xf4f4f2,0x5a5a5a,0x000000, 0x20262e,0xa7b4c2,0xffffff, 0xd9dde1,0x303840,0x050505  // Silver
};
static float3 rgb(uint v) {
    return float3((v>>16)&255,(v>>8)&255,v&255)/255;
}
static float3 grade(float t,int palette) {
    float3 lo=rgb(inks[palette*3]),mid=rgb(inks[palette*3+1]),hi=rgb(inks[palette*3+2]);
    return t<0.5 ? mix(lo,mid,t*2):mix(mid,hi,t*2-1);
}
static bool dots(float2 p,float angle,float f,float ink) {
    float2 q=fract(turn(p,angle)*f)-0.5;
    // Full coverage before a dot reaches its neighbors' centers.
    return length(q)<sqrt(max(0.0,ink))*0.74;
}

kernel void masquePicture(texture2d<float,access::write> out [[texture(0)]],texture2d<float> picture [[texture(1)]],
                          constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    constexpr int samples=8;
    // Eight rooks: no two samples share a row or a column.
    const float2 spots[samples]={float2(1,5),float2(3,1),float2(5,7),float2(7,3),float2(0,2),float2(2,6),float2(4,4),float2(6,0)};
    float n=u[0].x,px=2/n;
    int count=int(u[0].y);
    // Dark ink on a light sheet, instead of light on black. Loom can turn its
    // paper negative, so the smallest mipmap has the last word.
    bool paper=u[0].z>0.5 && dot(picture.sample(film,float2(0.5),level(12)).rgb,float3(0.299,0.587,0.114))>0.42;
    constant Layer *layers=(constant Layer *)(u+1);
    float3 total=0,plain=picture.read(tid).rgb;
    float3 grey=float3(0.299,0.587,0.114);
    for(int i=0;i<samples;i++) {
        float2 p=(float2(tid)+(spots[i]+0.5)/8)*px-1;
        float2 at=p;
        float zoom=1,shade=1;
        bool on[5]={false,false,false,false,false};
        float strength[5]={0,0,0,0,0};
        int palette=0;
        for(int j=0;j<count;j++) {
            constant Layer &l=layers[j];
            if(!inside(p,l)) continue;
            Cell c=pattern(p,l);
            if(!c.on) continue;
            int ink=int(l.what.y);
            on[ink]=!on[ink];strength[ink]=max(strength[ink],l.what.z);
            at+=c.at-p;zoom=max(zoom,c.zoom);shade*=c.shade;
            palette=int(l.more.x);
        }
        // A cancelled pair shows the untouched picture.
        bool any=on[0]||on[1]||on[2]||on[3]||on[4];
        if(!any) {total+=plain;continue;}
        float lod=clamp(log2(max(1.0,zoom))-0.3,0.0,6.0);
        float3 c=picture.sample(film,at*0.5+0.5,level(lod)).rgb;
        if(on[4]) {
            // Prism: the stage from the other side, its colors rolled apart.
            float2 q=-at*0.72;
            float3 g=float3(picture.sample(film,q*0.97*0.5+0.5,level(lod)).g,picture.sample(film,q*0.5+0.5,level(lod)).b,
                            picture.sample(film,q*1.03*0.5+0.5,level(lod)).r);
            float3 tint=rgb(inks[palette*3])*0.55;
            c=mix(c,1-(1-g)*(1-tint),strength[4]);
        }
        if(on[1]) {
            float light=saturate(dot(c,grey));
            c=mix(c,grade(paper ? 1-light*light:pow(light,0.7),palette),strength[1]);
        }
        if(on[2]) {
            // Print: two inks through turned screens, on light paper.
            float light=saturate(paper ? (1-dot(c,grey))*1.6:pow(dot(c,grey),0.65)*1.15);
            float3 deep=rgb(inks[palette*3]),bright=rgb(inks[palette*3+1]),base=rgb(inks[palette*3+2]);
            if(dot(deep,grey)>dot(base,grey)) {float3 t=deep;deep=base;base=t;}
            float3 sheet=base;
            if(dots(p,0.26,34,light*1.25)) sheet=bright;
            if(dots(p,1.31,34,light*light*0.95)) sheet=deep;
            c=mix(c,sheet,strength[2]);
        }
        if(on[3]) {
            // Engraving: black lines that swell where the stage is bright.
            // They follow a softened picture, so each one stays whole.
            float3 soft=picture.sample(film,at*0.5+0.5,level(max(lod,log2(n/80)))).rgb;
            float light=pow(dot(soft,grey),0.6)*1.1;
            light=saturate(paper ? 1.15-light:light);
            float line=abs(fract((p.x*0.5+p.y*0.866)*36+light*0.5)-0.5)*2;
            c=mix(c,float3(line<0.06+0.90*light ? 0.03:0.96),strength[3]);
        }
        if(on[0]) c=mix(c,1-c,strength[0]);
        total+=c*mix(1.0,shade,0.9);
    }
    out.write(float4(saturate(total/samples),1),tid);
}

// With no other instrument on stage, Masque dresses a glowing bullseye.
kernel void masqueCard(texture2d<float,access::write> out [[texture(0)]],constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float n=float(out.get_width());
    float2 p=(float2(tid)+0.5)*2/n-1;
    float r=length(p),a=atan2(p.y,p.x);
    float glow=exp(-r*r*2.4),rings=0.5+0.5*cos(r*19-0.6*cos(a*6));
    float3 warm=0.5+0.5*cos(float3(0.2,1.9,3.6)+r*2.6+0.5*sin(a*3));
    float3 c=float3(0.022,0.024,0.040)+warm*glow*(0.22+0.78*pow(rings,3.0));
    c+=float3(1,0.95,0.85)*0.8*exp(-r*r*70);
    out.write(float4(saturate(c),1),tid);
}
