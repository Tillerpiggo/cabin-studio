#include <metal_stdlib>
using namespace metal;

// Chroma colors a finished picture: the whole stage, or the layer of one track.
// Each note is one of twelve ways for color to arrive, in the palette of its
// octave. All mixing happens in OKLab, where halfway between two colors looks
// halfway, and what the picture shows keeps its lights and darks, so that its
// shapes stay readable. The alpha of a layer passes through untouched: a track
// is as solid afterwards as it was. ChromaCoat in Chroma.swift lays out the
// uniforms.
// Mostly one note sounds. Each pad has a kernel of its own for that, which is a
// lot faster than one that is ready for all of them. -1 stands for any mix.
constant int only [[function_constant(0)]];
constexpr sampler film(filter::linear,mip_filter::linear,address::mirrored_repeat);
constant float TAU=6.2831853;
constant float3 grey=float3(0.299,0.587,0.114);

struct Layer {
    float4 what; // pad, how much of it there is, step number, seed
    float4 time; // beats since the note began, since the last step, progress through the step, steps since it began
    float4 more; // how far gone after the note, its length, beats in a step, its share beside other notes
    float4 ink[10]; // four colors, what each is in the shade, then the night and the paper of the palette, in OKLab
};
// What a pad needs to know about the point it colors.
struct Spot {
    float2 p;       // from -1 to 1, y goes down
    float px;       // the size of a pixel
    float3 own;     // the color of the picture, in OKLab
    float s;        // how bright it is, from black to white. A sheet of paper is a little darker
    float figure;   // 1 where something is drawn, 0 on the black or the paper behind it
    float ground;   // 1 when the empty stage may take color too, 0 for the layer of one track
    float fine,pace;
    float turn;     // goes round once in about four bars, and a whole number of times in a loop
    float usual;    // the brightness of the picture as a whole
    float dim;      // deepens a picture that is bright all over, so that it takes color too
    bool paper;
};
struct Wet {float3 color;float cover;};

static uint mixbits(uint x) {x^=x>>15;x*=0x2c1b3c6du;x^=x>>12;x*=0x297a2d39u;return x^(x>>15);}
static float chance(int a,int b,int c) {return float(mixbits(uint(a)*0x9e3779b9u^uint(b)*0x85ebca6bu^uint(c)*0xc2b2ae35u)>>8)/16777216.0;}
// Two chances for the price of one.
static float2 pair(int a,int b,int c) {
    uint x=mixbits(uint(a)*0x9e3779b9u^uint(b)*0x85ebca6bu^uint(c)*0xc2b2ae35u);
    return float2(x&0xffffu,x>>16)/65536.0;
}
static float2 noise(float2 p) {
    float2 i=floor(p),f=p-i;
    f=f*f*f*(f*(f*6-15)+10);
    int x=int(i.x),y=int(i.y);
    return mix(mix(pair(x,y,7),pair(x+1,y,7),f.x),mix(pair(x,y+1,7),pair(x+1,y+1,7),f.x),f.y);
}
static float2 cloud(float2 p,int octaves) {
    float2 a=0;float g=0.5,all=0;
    for(int i=0;i<octaves;i++) {a+=g*noise(p);all+=g;p=float2(p.x*1.6-p.y*1.2,p.x*1.2+p.y*1.6)+7.3;g*=0.5;}
    return a/all;
}
static float peak(float3 c) {return max(c.r,max(c.g,c.b));}
static float ease(float x) {x=saturate(x);return x*x*(3-2*x);}
// Leaves at once, shoots a little past its place and is home before the next step.
static float hop(float x) {return 1-exp(-6*x)*cos(8*x)*(1-x*x);}

// MARK: Color
static float3 linear(float3 c) {return select(pow((c+0.055)/1.055,2.4),c/12.92,c<=0.04045);}
static float3 coded(float3 c) {c=max(c,0.0);return select(1.055*pow(c,1/2.4)-0.055,c*12.92,c<=0.0031308);}
static float3 lab(float3 c) {
    float3 m=pow(max(0.0,float3(dot(c,float3(0.4122214708,0.5363325363,0.0514459929)),dot(c,float3(0.2119034982,0.6806995451,0.1073969566)),
                                dot(c,float3(0.0883024619,0.2817188376,0.6299787005)))),1/3.0);
    return float3(dot(m,float3(0.2104542553,0.7936177850,-0.0040720468)),dot(m,float3(1.9779984951,-2.4285922050,0.4505937099)),
                  dot(m,float3(0.0259040371,0.7827717662,-0.8086757660)));
}
static float3 light(float3 c) {
    float3 m=float3(c.x+0.3963377774*c.y+0.2158037573*c.z,c.x-0.1055613458*c.y-0.0638541728*c.z,c.x-0.0894841775*c.y-1.2914855480*c.z);
    m=m*m*m;
    return float3(dot(m,float3(4.0767416621,-3.3077115913,0.2309699292)),dot(m,float3(-1.2684380046,2.6097574011,-0.3413193965)),
                  dot(m,float3(-0.0041960863,-0.7034186147,1.7076147010)));
}
// The nearest color a screen can show: less vivid, but as light and of the same
// hue. Clipping would leave flat patches.
static float3 fit(float3 c) {
    float g=saturate(dot(c,float3(0.2126,0.7152,0.0722)));
    float3 d=c-g;
    float hi=max(d.r,max(d.g,d.b)),lo=min(d.r,min(d.g,d.b)),k=1;
    if(g+hi>1) k=min(k,(1-g)/hi);
    if(g+lo<0) k=min(k,-g/lo);
    return g+d*k;
}
// From one color to another, without the grey that lies between opposites.
static float3 blend(float3 a,float3 b,float t) {
    float3 c=mix(a,b,t);
    float want=mix(length(a.yz),length(b.yz),t),have=length(c.yz);
    c.yz*=mix(1.0,want/max(have,1e-4),0.75*smoothstep(0.0,0.03,have));
    return c;
}
// A color of the palette, lit and in the shade. The shade has a hue of its own:
// a dark yellow would only be a dull green, so its shadows glow red.
struct Dye {float3 lit,dark;};
static Dye blend(Dye a,Dye b,float t) {Dye d;d.lit=blend(a.lit,b.lit,t);d.dark=blend(a.dark,b.dark,t);return d;}
static Dye dye(constant Layer &l,int i) {i=((i%4)+4)%4;Dye d;d.lit=l.ink[i].xyz;d.dark=l.ink[i+4].xyz;return d;}
static float3 night(constant Layer &l) {return l.ink[8].xyz;}
static float3 cream(constant Layer &l) {return l.ink[9].xyz;}
// All four colors in a circle.
static Dye wheel(constant Layer &l,float x) {float i=floor(x);return blend(dye(l,int(i)),dye(l,int(i)+1),ease(x-i));}
// A color as something dark, lit and shining wears it: from black through its
// shade to the color itself, and on to the paper of the palette.
static float3 wear(constant Layer &l,Dye d,float s) {
    if(s<0.34) return d.dark*(max(s,0.0)/0.34);
    if(s<0.70) return blend(d.dark,d.lit,ease((s-0.34)/0.36));
    return blend(d.lit,mix(cream(l),d.lit,0.12),ease((s-0.77)/0.36));
}
static float bright(float3 c,float dim=1) {return pow(mix(dot(c,grey),peak(c),0.4),0.82*dim);}
static float seen(texture2d<float> picture,float2 p,float lod,thread Spot &at) {
    return bright(saturate(picture.sample(film,p*0.5+0.5,level(lod)).rgb),at.paper ? 1:at.dim)*(at.paper ? 0.78:1.0);
}

// MARK: Twelve ways
// A ring of new color leaves the middle on every step, and the stage keeps it.
static Wet ripple(constant Layer &l,thread Spot &at,texture2d<float> picture) {
    float r=length(at.p),wave=0,rim=0,speed=max(1.05*at.pace,0.45/l.more.z);
    int steps=int(l.time.w),n=int(l.what.z),from=min(steps,5);
    Dye c=dye(l,n);float cover=0;
    for(int j=from;j>=0;j--) {
        float t=j==steps ? l.time.x:l.time.y+float(j)*l.more.z;
        float behind=1.62*(1-exp(-speed*t))-r,inside=smoothstep(-at.px,at.px,behind),fresh=exp(-0.75*t);
        Dye k=blend(dye(l,n-j),dye(l,n-j+1),0.65*smoothstep(0.02,0.75,behind));
        c=j==from ? k:blend(c,k,inside);
        cover=max(cover,inside);
        if(behind>0) wave+=exp(-behind*5.5)*sin(behind*30*at.fine)*fresh;
        rim=max(rim,exp(-abs(behind-0.006)*(behind>0 ? 60.0:260.0))*fresh);
    }
    // The color leaves the way it came.
    if(l.more.x>0) cover*=smoothstep(-at.px,at.px,r-1.6*ease(l.more.x));
    // Water bends what is seen through it.
    float s=seen(picture,at.p-at.p/max(r,1e-3)*wave*0.045,0,at);
    Wet w;w.cover=cover;
    w.color=wear(l,c,saturate(s*(1+0.35*wave)));
    w.color=mix(w.color,cream(l),saturate(rim*(0.22*at.ground+0.9*smoothstep(0.05,0.4,s))));
    return w;
}
// Two flat tones that trade places on both sides of a line. The line turns half
// way round on every step.
static Wet flip(constant Layer &l,thread Spot &at) {
    float fan=max(1.0,round(at.fine)),n=l.what.z;
    float a=atan2(at.p.y,at.p.x)+0.62+(n-1+hop(l.time.z))*TAU/2/fan;
    float side=smoothstep(-at.px,at.px,sin(fan*a)*length(at.p)/fan);
    int k=int(floor(n/4));
    Dye one=dye(l,k),two=dye(l,k+1);
    // The lines inside a flat tone stay visible.
    float high=smoothstep(0.38,0.48,at.s),deep=smoothstep(0.09,0.20,at.s),lines=0.62+(at.paper ? 0.10:0.36)*smoothstep(0.55,1.0,at.s);
    // On paper the lines are a darker shade of the sheet they lie on.
    float3 day=blend(at.paper ? wear(l,one,0.30):wear(l,two,0.42),wear(l,one,lines),high),dusk=blend(at.paper ? wear(l,two,0.30):wear(l,one,0.42),wear(l,two,lines),high);
    Wet w;w.color=blend(day,dusk,side)*deep;w.cover=1;
    return w;
}
// Lamps above the stage swing to a new place on every step.
static Wet gels(constant Layer &l,thread Spot &at) {
    int count=at.fine<0.6 ? 3:at.fine<1.35 ? 4:6,n=int(l.what.z),seed=int(l.what.w);
    Dye c;c.lit=0;c.dark=0;float all=1e-5,dark=1,much=0;
    for(int i=0;i<count;i++) {
        float x=((float(i)+0.5)/float(count)*2-1)*1.15;
        float was=(chance(seed+i,n-1,3)-0.5)*1.15-x*0.35,now=(chance(seed+i,n,3)-0.5)*1.15-x*0.35;
        float a=mix(was,now,ease(l.time.z*1.7))+0.05*sin(at.turn*3+float(i)*2.1);
        float2 d=float2(sin(a),cos(a)),q=at.p-float2(x,-1.30);
        float along=dot(q,d),aside=abs(q.x*d.y-q.y*d.x)/((0.035+0.205*along)*4.4/(float(count)+0.4));
        float beam=smoothstep(1.0,0.70,aside)*(1.10-0.16*along),core=pow(beam,4.0);
        Dye k=dye(l,i+n);
        c.lit+=k.lit*core;c.dark+=k.dark*core;all+=core;much+=length(k.lit.yz)*core;dark*=1-saturate(beam)*0.95;
    }
    c.lit/=all;c.dark/=all;
    c.lit.yz*=mix(1.0,min(2.5,much/all/max(length(c.lit.yz),1e-3)),0.8*smoothstep(0.0,0.03,length(c.lit.yz)));
    // Outside of the beams the picture stands in the dark, and where they pass
    // the air itself glows a little.
    float beam=1-dark,s=at.s*(0.20+0.92*beam);
    Dye hall;hall.lit=mix(night(l),float3(0.62,at.own.yz),0.45);hall.dark=night(l);
    Wet w;w.color=mix(wear(l,hall,at.s*0.55),wear(l,c,min(s,1.0)),smoothstep(0.0,0.25,beam));w.cover=1;
    w.color=mix(w.color,wear(l,c,0.24*beam),at.ground*beam*(1-smoothstep(0.02,0.35,at.s)));
    return w;
}
// Paint wells up from below, a new color on every step, and covers all that is
// dark. The lights stand out of it.
static Wet flood(constant Layer &l,thread Spot &at) {
    int steps=int(l.time.w),n=int(l.what.z);
    float high=0.52/max(0.5,at.fine),rise=1-exp(-5.0*l.time.z);
    float drain=ease(l.more.x)*(float(min(steps,8)+1)*high+0.3),slosh=0.10*exp(-3.2*l.time.y)*sin(l.time.y*9);
    Wet w;w.cover=0;
    Dye paint=dye(l,n);float lip=0;
    for(int j=min(steps,8);j>=0;j--) {
        float q=at.p.x,way=(n-j)%2==0 ? 1:-1;
        float wave=0.050*sin(q*3.3+way*at.turn*2+float(n-j)*1.7)+0.026*sin(q*7.1-way*at.turn*3+float(n-j)*2.9)+slosh*q*way;
        float below=at.p.y-(1.02-high*(float(j)+rise)+wave+drain),in=smoothstep(-at.px,at.px,below);
        Dye c=dye(l,n-j);
        c.lit=mix(c.lit,c.dark,0.16*smoothstep(0.0,high,below));
        paint.lit=mix(paint.lit,c.lit,in);paint.dark=mix(paint.dark,c.dark,in);w.cover=max(w.cover,in);
        lip=mix(lip,exp(-below*42),in);
    }
    // What stands in the paint is dark, and its lights shine.
    float3 shape=mix(paint.dark,cream(l),smoothstep(0.58,0.98,at.s));
    w.color=mix(blend(paint.lit,shape,smoothstep(0.10,0.55,at.figure)),cream(l),lip*0.55);
    w.cover*=max(at.ground,at.figure);
    return w;
}
// A film of oil. How thick it is follows the light and the folds of the picture.
static Wet oil(constant Layer &l,thread Spot &at,texture2d<float> picture) {
    float soft=seen(picture,at.p,log2(float(picture.get_width())/70),at);
    float2 q=at.p*1.35+l.what.w*0.37;
    q+=0.42*sin(q.yx*1.9+float2(at.turn,1.3-at.turn));
    q+=0.24*sin(q.yx*3.7+float2(2.1-at.turn*2,at.turn));
    q+=0.12*sin(q.yx*7.9+float2(at.turn*2,4.0));
    float thick=(0.5+0.5*sin(q.x*1.5+q.y*1.1))*0.95+1.05*soft+0.30*at.s;
    float x=thick*3.1*at.fine+l.what.z-1+hop(l.time.z),sheen=0.5+0.5*cos(x*TAU);
    float s=max(at.s,at.ground*(0.10+0.10*sheen));
    Wet w;w.color=wear(l,wheel(l,x),saturate(s*(0.92+0.22*sheen)));w.cover=1;
    // The bright rim of every band.
    w.color.x+=0.10*pow(sheen,8.0)*smoothstep(0.2,0.6,at.s);
    return w;
}
// Like a strobe, four times in a step the picture leaves a print of itself. The
// prints drift off, each in a color of its own. The brightest wins, so what
// stands still has one color and what moves drags the others behind it.
// `strobe` is the age of the newest print and its number.
static Wet trails(constant Layer &l,thread Spot &at,array<texture2d<float>,3> past,float2 strobe) {
    int n=int(l.what.z);
    float now=at.paper ? 1-at.s/0.78:at.s,most=now,all;
    float v[3];
    for(int k=0;k<3;k++) {
        float age=strobe.x+float(k),x=seen(past[k],at.p*(1-0.052*age*(0.3+0.7*at.pace)),0,at);
        v[k]=(at.paper ? 1-x/0.78:x)*(1-age*age/9);most=max(most,v[k]);
    }
    Dye c=dye(l,n);
    all=exp((now-most)*16);c.lit*=all;c.dark*=all;
    for(int k=0;k<3;k++) {
        float g=exp((v[k]-most)*16);
        Dye d=dye(l,n+1+(int(strobe.y)-k+3)%3);
        c.lit+=d.lit*g;c.dark+=d.dark*g;all+=g;
    }
    c.lit/=all;c.dark/=all;
    Wet w;w.cover=1;
    w.color=at.paper ? blend(at.own,wear(l,c,0.75-0.4*most),smoothstep(0.08,0.5,most)):wear(l,c,most);
    return w;
}
// Every hue on stage is recast in one of four colors that go together. They
// change parts on every step.
static Wet recast(constant Layer &l,thread Spot &at,texture2d<float> picture) {
    float3 soft=lab(linear(saturate(picture.sample(film,at.p*0.5+0.5,level(max(0.0,log2(float(picture.get_width())/300)))).rgb)));
    // What has no hue goes by how bright it is. Paper is never quite white.
    float hue=smoothstep(at.paper ? 0.05:0.02,at.paper ? 0.09:0.05,length(soft.yz));
    Dye was=dye(l,0),now=was;
    for(int k=0;k<2;k++) {
        float x=k==0 ? saturate(at.s)*3.3:atan2(soft.z,soft.y)/TAU*4*max(1.0,round(at.fine))+0.35,cell=floor(x),f=smoothstep(0.9,1.0,x-cell);
        int i=int(cell+l.what.z);
        Dye a=blend(dye(l,i-1),dye(l,i),f),b=blend(dye(l,i),dye(l,i+1),f);
        was=k==0 ? a:blend(was,a,hue);now=k==0 ? b:blend(now,b,hue);
    }
    Wet w;w.color=wear(l,blend(was,now,ease(l.time.z*3.5)),at.s);w.cover=1;
    return w;
}
// Light bursts out of everything bright and falls apart into the colors of the
// palette on every step, and is back before the next.
static Wet refract(constant Layer &l,thread Spot &at,texture2d<float> picture) {
    float x=l.time.z,reach=0.62*(0.35+0.65*at.pace)*(0.14+0.86*(1-exp(-16*x))*pow(1-x,1.3)*1.12);
    const int looks=14;
    float lod=max(0.0,log2(reach*length(at.p)*float(picture.get_width())/2/float(looks)*2.4));
    float most=at.paper ? 0:at.s,all=1e-5;Dye c;c.lit=0;c.dark=0;
    for(int i=1;i<looks;i++) {
        // From here back to the middle: the farther, the later in the rainbow.
        float u=float(i)/float(looks);
        float v=seen(picture,at.p*(1-reach*u),lod*smoothstep(0.0,0.25,u),at);
        v=(at.paper ? saturate(0.84-v/0.78)*1.3:v)*(1-0.62*u);
        float g=v*v,x=u*3.6*max(1.0,at.fine)+l.what.z,i0=floor(x);g*=g;g*=g;
        int a=int(i0)%4,b=(a+1)%4;
        c.lit+=mix(l.ink[a].xyz,l.ink[b].xyz,x-i0)*g;c.dark+=mix(l.ink[a+4].xyz,l.ink[b+4].xyz,x-i0)*g;all+=g;most=max(most,v);
    }
    c.lit/=all;c.dark/=all;
    // Around a single track the light falls on its neighbors, which stay visible.
    if(at.ground<0.5 && !at.paper) most*=mix(0.5,1.0,smoothstep(0.02,0.30,at.s));
    float own=at.paper ? 0:smoothstep(0.72,1.0,at.s);
    Wet w;w.cover=1;
    w.color=at.paper ? mix(blend(at.own,wear(l,c,0.68),smoothstep(0.06,0.50,most)),night(l),0.85*at.figure):blend(wear(l,c,most),mix(cream(l),at.own,0.2),own);
    return w;
}
// Four looks at a small copy, weighed so that its pixels do not show.
static float4 smoothly(texture2d<float> t,float2 st,float lod) {
    float2 size=float2(t.get_width(uint(lod)),t.get_height(uint(lod))),q=st*size-0.5,i=floor(q),f=q-i;
    float2 a=(1-f)*(1-f)*(1-f)/6,b=(4-6*f*f+3*f*f*f)/6,c=(1+3*f+3*f*f-3*f*f*f)/6,d=f*f*f/6;
    float2 g=a+b,h=c+d,x=(i-0.5+b/g)/size,y=(i+1.5+d/h)/size;
    return (t.sample(film,float2(x.x,x.y),level(lod))*g.x+t.sample(film,float2(y.x,x.y),level(lod))*h.x)*g.y
          +(t.sample(film,float2(x.x,y.y),level(lod))*g.x+t.sample(film,float2(y.x,y.y),level(lod))*h.x)*h.y;
}
// Bands of color stand around every shape and walk away from it.
static Wet aura(constant Layer &l,thread Spot &at,texture2d<float> picture) {
    float first=floor(log2(float(picture.get_width()))-6.2)-1,near=0,sum=0,here=0;
    float2 st=at.p*0.5+0.5;
    for(int i=0;i<7;i++) {
        float v=bright(saturate(smoothly(picture,st,max(0.0,first+float(i))).rgb));
        v=at.paper ? saturate((0.93-v)*1.6):pow(v,at.dim);
        float g=pow(1.22,float(i));
        near+=g*min(1.0,v*1.15);sum+=g;
        if(i==2) here=v;
    }
    near/=sum;
    // A map with lines of equal light. Far from everything each band is as wide
    // as the one before it.
    float x=(3.6*(1-here)-log2(near+0.04)*1.5)*at.fine-(l.what.z-1+hop(l.time.z)),cell=floor(x),f=x-cell;
    Dye c=blend(dye(l,int(cell)),dye(l,int(cell)+1),smoothstep(0.92,1.0,f));
    float glow=smoothstep(0.02,0.30,near)*(0.62-0.26*f)*at.ground;
    float s=at.paper ? min(at.s,0.42+0.34*f):max(at.s*(0.80+0.2*f),glow);
    Wet w;w.color=wear(l,c,s);w.cover=1;
    // Each band has a bright edge.
    w.color=mix(w.color,cream(l),0.55*smoothstep(0.07,0.0,min(f,1-f))*smoothstep(0.05,0.35,s));
    return w;
}
// The sun comes up over the length of the note, and what stands before it is
// dark where it was bright.
static Wet sunrise(constant Layer &l,thread Spot &at,texture2d<float> picture) {
    float up=ease(l.time.x/max(0.5,l.more.y)),sun=mix(1.30,-0.12,up),size=0.52,dawn=0.35+0.65*up;
    float2 q=at.p-float2(0,sun);
    float d=length(q)/size,disc=smoothstep(at.px/size,-at.px/size,d-1),above=saturate((sun+0.25-at.p.y)/1.9);
    Dye sky=above<0.45 ? blend(dye(l,0),dye(l,1),ease(above/0.45)):blend(dye(l,1),dye(l,2),ease((above-0.45)/0.55)),gold=dye(l,3);
    if(at.p.y>sun+0.25) sky=blend(dye(l,0),gold,saturate((at.p.y-sun-0.25)*0.8));
    Dye ball=gold;ball.lit=blend(cream(l),gold.lit,ease(q.y/size*0.55+0.42));
    float halo=exp(-max(0.0,d-1)*1.7);
    float3 lit=wear(l,sky,saturate(at.s*(0.62+0.48*halo*dawn))),air=wear(l,blend(sky,gold,0.6*halo),(0.10+0.36*halo)*dawn);
    if(at.paper) lit=wear(l,sky,at.s*(0.80+0.22*halo*dawn));
    float3 c=blend(air*at.ground,lit,at.paper ? 1:max(1-at.ground,smoothstep(0.05,0.5,at.figure)));
    // On a full stage only what is brighter than the rest casts a shadow.
    float rest=pow(at.usual,at.dim)*mix(0.3,0.95,smoothstep(0.35,0.70,at.usual)),dark=smoothstep(0.10,0.72,(at.s-rest)/(1-rest*0.8));
    // A thing with dark places of its own is told from the empty stage by the
    // light around them, and keeps a little of its shape.
    float thing=at.paper ? 0:smoothstep(0.05,0.20,seen(picture,at.p,log2(0.045/at.px),at)-max(0.10,1.15*pow(at.usual,at.dim)));
    float3 shadow=mix(mix(gold.dark,night(l),0.6*smoothstep(0.55,1.0,at.s)),wear(l,sky,at.s*0.62),thing);
    float3 before=at.ground>0 ? blend(ball.lit,shadow,at.paper ? at.figure:max(dark,thing)):wear(l,ball,at.s);
    Wet w;w.color=blend(c,before,disc);w.cover=1;
    return w;
}
// Drops of ink in water. A new one falls on every step.
static Wet drops(constant Layer &l,thread Spot &at) {
    int steps=int(l.time.w),n=int(l.what.z),seed=int(l.what.w),from=min(steps,3);
    Dye paint=dye(l,n);float cover=0,thick=0;
    float2 round=0.45*float2(cos(at.turn),sin(at.turn));
    float2 drift=cloud(at.p*1.5*at.fine+round,3)-0.5,curl=cloud(at.p*4.1*at.fine+drift*3+11,2)-0.5;
    for(int j=from;j>=0;j--) {
        float t=(j==steps ? l.time.x:l.time.y+float(j)*l.more.z)*max(at.pace,0.5/l.more.z),grow=1-exp(-1.15*t);
        float a=(float(n-j)*0.382+chance(seed,n-j,5)*0.2)*TAU;
        float2 q=at.p-(j==steps ? 0.12:0.62)*float2(cos(a),sin(a))+drift*(0.35+1.30*grow)+curl*(0.10+0.42*grow);
        float reach=0.10+1.25*grow,d=(length(q)-reach)/(0.10+0.20*grow),in=smoothstep(0.5,-0.4,d);
        // Pigment gathers at the edge of a drop, and is thin in the middle.
        float2 grain=cloud(at.p*2.6+curl*4.5+drift*4+float(n-j)*3.7,2);
        float rim=exp(-(d+0.25)*(d+0.25)*2.2),body=0.50+0.60*grain.y;
        Dye c=blend(dye(l,n-j),dye(l,n-j+1),0.65*smoothstep(0.35,0.75,grain.x));
        c.lit=mix(c.lit,c.dark,rim*0.35);
        paint=j==from ? c:blend(paint,c,in);thick=mix(thick,saturate(body+rim*0.4),in);cover=max(cover,in);
    }
    Wet w;w.cover=cover*(1-ease(l.more.x));
    w.color=wear(l,paint,max(at.s,at.ground*(0.06+0.36*thick)*(1-at.figure)));
    return w;
}
// A window of colored glass. Panes change color in a wave from the middle.
static Wet glass(constant Layer &l,thread Spot &at,texture2d<float> picture) {
    float f=2.5*max(0.4,at.fine);int seed=int(l.what.w);
    float2 q=at.p*f,i=floor(q),near=0,cell=0;
    float best=9,lead=9;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
        float2 g=i+float2(x,y),o=g+0.5+0.80*(pair(int(g.x),int(g.y),seed)-0.5)-q;
        float d=dot(o,o);
        if(d<best) {best=d;near=o;cell=g;}
    }
    for(int y=-2;y<=2;y++) for(int x=-2;x<=2;x++) {
        float2 g=cell+float2(x,y),o=g+0.5+0.80*(pair(int(g.x),int(g.y),seed)-0.5)-q,m=o-near;
        if(x || y) lead=min(lead,0.5*dot(near+o,m)*rsqrt(dot(m,m)));
    }
    float2 heart=(q+near)/f;
    float luck=chance(int(cell.x),int(cell.y),seed+500),late=min(0.6,length(heart)*0.42);
    Dye c=dye(l,int(floor(luck*4)+l.what.z)-(l.time.z<late ? 1:0));
    // Panes are not flat: each looks at its own bit of the picture.
    float2 look=at.p+(heart-at.p)*0.16+0.05*(pair(int(cell.x),int(cell.y),4)-0.5);
    float flash=l.time.z<late ? 0:exp(-7*(l.time.z-late));
    float glow=(0.23+0.10*luck+0.10*dot(near/f,float2(0.6,0.8))+0.12*flash)*at.ground;
    float s=max(seen(picture,look,0,at),glow);
    Wet w;w.color=wear(l,c,saturate(s*(1+0.25*flash)));w.cover=1;
    float line=smoothstep(0.034+at.px*f,0.034,lead),bevel=smoothstep(0.09,0.034,lead)*(1-line);
    w.color.x+=bevel*0.10*dot(normalize(near+1e-4),float2(-0.6,-0.8))*smoothstep(0.05,0.4,s);
    w.color*=1-0.93*line;
    return w;
}

kernel void chromaPicture(texture2d<float,access::write> out [[texture(0)]],texture2d<float> picture [[texture(1)]],
                          array<texture2d<float>,3> past [[texture(2)]],constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float4 was=picture.read(tid);
    float3 plain=saturate(was.rgb);
    constant Layer *layers=(constant Layer *)(u+3);
    Spot at;
    // The alpha of a layer says where it is paper. Loom can turn its own
    // negative, so the smallest copy has the last word.
    at.paper=(u[0].w>0.5 ? was.a:u[0].z)>0.5 && dot(picture.sample(film,float2(0.5),level(12)).rgb,grey)>0.42;
    at.p=(float2(tid)+0.5)*2/u[0].x-1;at.px=2/u[0].x;at.own=lab(linear(plain));
    float v=bright(saturate(plain+(chance(int(tid.x),int(tid.y),3)-0.5)/255*step(0.004,peak(plain))));
    at.fine=u[1].y;at.pace=u[1].z;at.turn=u[2].x;
    at.usual=bright(saturate(picture.sample(film,float2(0.5),level(12)).rgb));at.dim=1+1.4*smoothstep(0.40,0.85,at.usual);
    at.s=at.paper ? v*0.78:pow(v,at.dim);
    at.figure=at.paper ? smoothstep(0.90,0.35,v):smoothstep(0.05,0.62,v);
    at.ground=u[0].w>0.5 ? 0:1;
    float3 sum=0;float all=0,much=0,most=0;
    for(int i=0;i<(only<0 ? int(u[0].y):1);i++) {
        constant Layer &l=layers[i];
        Wet w;
        switch(only<0 ? int(l.what.x):only) {
        case 0:w=ripple(l,at,picture);break;
        case 1:w=flip(l,at);break;
        case 2:w=gels(l,at);break;
        case 3:w=flood(l,at);break;
        case 4:w=oil(l,at,picture);break;
        case 5:w=trails(l,at,past,u[2].yz);break;
        case 6:w=recast(l,at,picture);break;
        case 7:w=refract(l,at,picture);break;
        case 8:w=aura(l,at,picture);break;
        case 9:w=sunrise(l,at,picture);break;
        case 10:w=drops(l,at);break;
        default:w=glass(l,at,picture);break;
        }
        // Notes that sound together share the point, as if their paints had been
        // stirred. It gets no brighter by it, and as strong as the strongest.
        float k=w.cover*l.what.y,share=k*l.more.w;
        sum+=w.color*share;all+=share;much+=length(w.color.yz)*share;most=max(most,k);
    }
    if(most<=0.0005 || all<=0) {out.write(was,tid);return;}
    float3 c=sum/all;
    float have=length(c.yz);
    c.yz*=mix(1.0,much/all/max(have,1e-4),0.75*smoothstep(0.0,0.03,have))*u[1].x;
    float3 now=saturate(coded(fit(light(blend(at.own,c,saturate(most*u[1].w))))));
    // Soft colors would show the steps of an 8-bit picture.
    now=saturate(now+(chance(int(tid.x),int(tid.y),1)-0.5)/255*step(0.004,peak(now)));
    out.write(float4(now,was.a),tid);
}

// With nothing on stage, the colors play on folds of white silk.
kernel void chromaSilk(texture2d<float,access::write> out [[texture(0)]],constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float t=u[2].x;
    float2 p=(float2(tid)+0.5)*2/u[0].x-1,q=p*1.15+float2(0.3,-0.2);
    q+=0.55*sin(q.yx*1.7+float2(0.6+0.22*sin(t),2.1+0.22*cos(t)));
    q+=0.32*sin(q.yx*2.9+float2(3.4+0.30*cos(t),0.9+0.30*sin(t)));
    q+=0.16*sin(q.yx*5.3+float2(1.2,4.4)+0.35*sin(t+1));
    float fold=0.5+0.5*sin(q.x*3.1+q.y*2.3),edge=0.5+0.5*sin(q.x*3.1+q.y*2.3+1.1);
    float c=(0.045+0.80*pow(fold,2.2)+0.22*pow(edge,14.0))*(1-0.42*smoothstep(0.55,1.45,length(p)));
    out.write(float4(float3(saturate(c*u[2].y)),1),tid);
}
