#include <metal_stdlib>
using namespace metal;

// Insert effects. A layer is one instrument drawn alone. Its alpha says what a
// pixel is: 0 is light, which adds to what is behind it, 1 is paper, which goes
// under everything, and -1 is a solid, which hides what is behind it. Effects
// that move the picture move its alpha along. Turning light into its negative
// makes it paper and back, but a solid stays one.
//
// u[0] size, beat, mix, taps      u[1] the first four knobs
// u[2] lane color, 1 for a solid
//      among other instruments    u[3] symmetry strike
// u[4...15] one action each: level, open, shut, age
// u[16], u[17] current and previous fold: count, style, open, shut
constexpr sampler soft(filter::linear,address::clamp_to_edge);
constexpr sampler folded(filter::linear,address::mirrored_repeat);
struct Tap {float4 place,look;};

static float hash(float2 p) {
    p=fract(p*float2(0.1031,0.1030));
    p+=dot(p,p.yx+33.33);
    return fract((p.x+p.y)*p.y*37.17);
}
static float noise(float2 p) {
    float2 i=floor(p),f=fract(p);
    f=f*f*(3-2*f);
    return mix(mix(hash(i),hash(i+float2(1,0)),f.x),mix(hash(i+float2(0,1)),hash(i+1),f.x),f.y);
}
static float cloud(float2 p) {
    float a=0,g=0.55;
    for(int i=0;i<4;i++) {a+=g*noise(p);p=float2(p.x*1.6-p.y*1.2,p.x*1.2+p.y*1.6)+7.3;g*=0.5;}
    return a;
}
static float2 turn(float2 p,float a) {float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
static float luma(float3 c) {return dot(c,float3(0.299,0.587,0.114));}
static float peak(float3 c) {return max(c.r,max(c.g,c.b));}
// Signed, because on paper a tail is what the ink takes away.
static float3 tinted(float3 c,float turns) {
    float a=turns*6.2831853,k=0.57735;
    return c*cos(a)+cross(float3(k),c)*sin(a)+k*dot(float3(k),c)*(1-cos(a));
}
static float3 hue(float3 c,float turns) {return max(0.0,tinted(c,turns));}
static float3 screen(float3 a,float3 b) {return 1-(1-saturate(a))*(1-saturate(b));}
// How much a pixel hides what is behind it.
static float solid(float4 c) {return saturate(-c.a);}
static float2 uv(float2 p) {return p*0.5+0.5;}
// What an empty page of this layer looks like. Black for light, the paper
// itself for ink.
static float3 ground(texture2d<float> t) {
    if(t.sample(soft,float2(0.5)).a<0.5 && t.sample(soft,float2(0.02)).a<0.5) return 0;
    float3 lo=1,hi=0;
    for(int i=0;i<8;i++) {
        float a=i*0.7853982+0.2;
        float3 c=t.sample(soft,0.5+0.485*float2(cos(a),sin(a))).rgb;
        lo=min(lo,c);hi=max(hi,c);
    }
    return luma(hi+lo)>0.9 ? hi:lo;
}
// Voronoi cells: nearest point, its id and distance to the border.
static float4 shards(float2 p) {
    float2 i=floor(p),best=0,cell=0;
    float d=9,e=9;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
        float2 g=float2(x,y),o=float2(hash(i+g),hash(i+g+19.7)),r=g+o-fract(p);
        float l=dot(r,r);
        if(l<d) {e=d;d=l;best=r;cell=i+g;} else e=min(e,l);
    }
    return float4(best,hash(cell+3.1),sqrt(e)-sqrt(d));
}

// Half or a quarter of the size, without losing thin lines.
kernel void shrinkLayer(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],
                        uint2 tid [[thread_position_in_grid]]) {
    float2 step_=1/float2(out.get_width()),at=(float2(tid)+0.5)*step_;
    float4 c=0;
    for(int y=0;y<2;y++) for(int x=0;x<2;x++) c+=in.sample(soft,at+(float2(x,y)-0.5)*0.5*step_);
    out.write(c/4,tid);
}
// Lays one finished layer over the picture so far. u: how much of the light
// behind it its own light takes away, 1 if only the brighter of the two shows,
// 1 if the alpha under it says where paper is, 1 for the last layer.
kernel void lay(texture2d<float,access::write> out [[texture(0)]],texture2d<float,access::read> under [[texture(1)]],
                texture2d<float,access::read> layer [[texture(2)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float4 a=under.read(tid),b=layer.read(tid);
    float hides=solid(b),page=saturate(b.a),white=u.z>0.5 ? saturate(a.a):0;
    b.rgb=saturate(b.rgb);
    float3 back=a.rgb*(1-hides),light=u.y>0.5 ? max(back,b.rgb):b.rgb+back*(1-u.x*b.rgb);
    // Light cannot show on paper, so there it covers by its brightness.
    float over=smoothstep(0.02,0.75,peak(b.rgb)),above=smoothstep(0.02,0.75,peak(a.rgb));
    light=mix(light,mix(mix(a.rgb,b.rgb,over),b.rgb+back,hides),white);
    float3 paper=mix(mix(b.rgb,a.rgb,above),a.rgb*b.rgb,white),c=saturate(mix(light,paper,page));
    // A little noise keeps long soft tails free of steps.
    c+=(hash(float2(tid))-0.5)/255*step(0.002,peak(c));
    out.write(float4(saturate(c),u.w>0.5 ? 1:max(white,page)),tid);
}

kernel void echo(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                 array<texture2d<float>,10> past [[texture(3)]],constant float4 *u [[buffer(0)]],constant Tap *taps [[buffer(1)]],
                 uint2 tid [[thread_position_in_grid]]) {
    float2 p=(float2(tid)+0.5)/u[0].x*2-1;
    float4 now=dry.sample(soft,uv(p));
    float3 light=0,ink=0;float held=0;
    int count=int(u[0].w);
    for(int k=0;k<count;k++) {
        Tap t=taps[k];
        float2 q=turn(p-t.place.zw,-t.place.y)/t.place.x;
        // Fade out before the edge of the old picture, so no frame shows.
        float frame=max(abs(q.x),abs(q.y)),round=length(q);
        float fade=smoothstep(1.0,0.86,frame)*(t.place.x>1.02 ? 1:smoothstep(1.12,t.place.x<0.5 ? 0.9:0.70,round))*t.look.x;
        if(fade<=0.002) continue;
        float4 c=past[k].sample(soft,uv(q));
        float3 base=c.a>0.5 ? ground(past[k]):float3(0);
        if(c.a>0.5) ink+=(c.rgb-base)*fade*0.62;
        else {
            // Mostly the brighter of the two: pictures that fill the frame
            // must not add up to white.
            // Older repeats of a solid stand behind newer ones.
            float3 old=hue(c.rgb,t.look.y)*fade*1.25*(1-held);
            light=mix(mix(max(light,old),screen(light,old),0.22),light+old,smoothstep(0.0,0.1,held));
            held+=(1-held)*min(1.0,solid(c)*fade*1.25);
        }
    }
    // Repeats sit behind the sound that made them.
    float thing=solid(now);
    light*=1-thing;
    float3 wet=mix(max(now.rgb,light),screen(now.rgb,light),0.35)+ink;
    if(now.a>0.5 || thing>0) wet=now.rgb+light+ink;
    out.write(mix(now,float4(saturate(wet),now.a>0 ? now.a:-(1-(1-thing)*(1-held))),min(1.0,u[0].z)),tid);
}

// Adds a past picture to the tail. The caller blurs between additions, so the
// older a picture is, the more it has dissolved.
kernel void gather(texture2d<float,access::write> out [[texture(0)]],texture2d<float> tail [[texture(1)]],
                   texture2d<float> next [[texture(2)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 at=(float2(tid)+0.5)/float2(out.get_width());
    float4 c=next.sample(soft,at);
    float3 base=c.a>0.5 ? ground(next):float3(0);
    float3 old=u.y>0.5 ? tail.sample(soft,at).rgb:float3(0);
    out.write(float4(old+(c.rgb-base)*u.x,c.a),tid);
}
kernel void reverb(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                   texture2d<float> tail [[texture(2)]],texture2d<float> wide [[texture(3)]],
                   constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 p=(float2(tid)+0.5)/u[0].x*2-1;
    float4 now=dry.sample(soft,uv(p));
    float t=u[0].y,size=u[1].x,bloom=u[1].y,motion=u[1].z,tint=u[1].w,r=length(p),a=atan2(p.y,p.x);
    float3 wet=0,color=mix(float3(1),u[2].rgb*1.5,min(1.0,tint*0.6));
    float2 mid=normalize(p+1e-5);
    float g;
    #define TAIL(q) tail.sample(soft,uv(q)).rgb
    #define WIDE(q) wide.sample(soft,uv(q)).rgb
    if((g=u[4].x)>0.002) wet+=g*(1.5*WIDE(p*(1-0.10*size))+0.8*TAIL(p*(1-0.05*size)));
    if((g=u[5].x)>0.002) {
        // Shimmer: every reflection is a little higher, wider and bluer.
        float3 c=0;
        for(int k=1;k<=5;k++) {
            float2 q=p/(1+0.13*size*k);q.y+=0.085*k*size;
            q.x+=0.015*k*sin(t*motion*1.6+k*2.1+q.y*5);
            c+=tinted(TAIL(q),0.07*k)*pow(0.77,float(k));
        }
        float2 field=p*15+float2(0,t*motion*1.2),cell=floor(field);
        float star=hash(cell),twinkle=pow(0.5+0.5*sin(t*motion*5+star*50),4.0);
        float2 at=fract(field)-0.25-0.5*float2(hash(cell+5),hash(cell+9));
        wet+=g*c*(0.8+step(0.55,star)*twinkle*9*exp(-dot(at,at)*160));
    }
    if((g=u[6].x)>0.002) {
        // Plate: thin metal rings sideways in many narrow copies.
        float3 c=0;
        for(int k=-6;k<=6;k++) c+=TAIL(p+float2(k*0.034*size,0.006*sin(k*2.0+t*9*motion)))*exp(-0.06*k*k);
        wet+=g*c*0.34*(0.86+0.14*sin(p.y*230+t*motion*20));
    }
    if((g=u[7].x)>0.002) {
        // Cathedral: shafts of light leave the picture from the middle.
        float3 c=0;
        float2 q=p;
        float weight=1;
        for(int k=0;k<18;k++) {q*=1-0.042*size;c+=TAIL(q)*weight;weight*=0.925;}
        float shaft=0.55+0.75*pow(noise(float2(a*5.5,t*0.32*motion)),1.6);
        wet+=g*c*0.165*shaft+g*0.4*WIDE(p);
    }
    if((g=u[8].x)>0.002) {
        float age=u[8].w,wobble=exp(-age*0.9)+0.18;
        float2 q=p+mid*0.13*size*wobble*sin(r*17-age*13*max(0.2,motion));
        q+=float2(-mid.y,mid.x)*0.05*wobble*sin(r*11-age*8);
        wet+=g*(1.25*TAIL(q)+0.5*WIDE(q));
    }
    if((g=u[9].x)>0.002) {
        // Room: four walls, each showing the picture folded back.
        float wall=1-0.27*min(1.5,size);
        float2 q=abs(p),over=max(0.0,q-wall);
        float2 back=sign(p)*(min(q,wall)-over*2.3);
        float side=step(wall,max(q.x,q.y));
        float line=exp(-abs(max(q.x,q.y)-wall)*70);
        wet+=g*(side*TAIL(back)*1.35*exp(-3.0*max(over.x,over.y))+(1-side)*0.42*WIDE(p)+line*WIDE(back)*0.8);
    }
    if((g=u[10].x)>0.002) {
        float3 c=0;
        for(int k=1;k<=6;k++) {
            float z=k+fract(t*motion*0.5),s=pow(1+0.42*size,z);
            float2 q=turn(p,0.09*z*motion)*s;
            float fade=smoothstep(1.0,0.75,max(abs(q.x),abs(q.y)))*exp(-0.23*z)*min(1.0,z-0.98+0.1);
            c+=TAIL(q)*fade;
            q=turn(p,-0.05*z*motion)/s;
            c+=TAIL(q)*exp(-0.62*z)*0.8;
        }
        wet+=g*c*1.1;
    }
    if((g=u[11].x)>0.002) {
        float2 drift=float2(t*0.10,-t*0.17)*motion;
        float2 w=float2(cloud(p*2.1+drift),cloud(p*2.1+drift+11.3))-0.5;
        float density=smoothstep(0.24,0.82,cloud(p*1.7+w*1.8-drift));
        wet+=g*(WIDE(p+w*0.75*size)*2.1+TAIL(p+w*0.45*size)*0.8)*(0.25+1.25*density);
    }
    if((g=u[12].x)>0.002) {
        // Halo: the light bends into rings, each color at its own radius.
        float3 c=0;
        for(int k=0;k<3;k++) {
            float reach=(0.42+0.10*k)*size*(1+0.04*sin(t*motion));
            c.r+=TAIL(p-mid*(reach-0.035)).r;c.g+=TAIL(p-mid*reach).g;c.b+=TAIL(p-mid*(reach+0.035)).b;
            c+=0.35*TAIL(p+mid*reach*0.8);
        }
        wet+=g*c*0.52;
    }
    if((g=u[13].x)>0.002) {
        float column=noise(float2(p.x*17,3.7)),slide=min(1.6,u[13].w*0.4*max(0.2,motion));
        float3 c=0;
        for(int k=1;k<=12;k++) {
            float2 q=p-float2(0,k*0.075*size*(0.25+column)*slide);
            float3 d=TAIL(q)*exp(-0.13*k)*smoothstep(-1.05,-0.75,q.y);
            c=select(c,d,abs(d)>abs(c));
        }
        wet+=g*c*(1.5+0.9*noise(float2(p.x*60,1)));
    }
    if((g=u[14].x)>0.002) {
        // Reverse: the next picture gathers out of a haze and lands on time.
        float far=1-g;
        float3 c=0;
        for(int k=0;k<8;k++) c+=TAIL(turn(p,far*far*0.7*motion)*(1-far*size*0.10*k));
        wet+=g*g*c*0.2+g*0.7*WIDE(p*(1-0.4*far));
    }
    if((g=u[15].x)>0.002) {
        float3 c=0;
        for(int k=0;k<5;k++) {
            float2 q=turn(p,0.13*k*sin(t*0.21*motion)+0.05*k)/(1+0.16*k*size);
            c+=tinted(TAIL(q),0.05*k*sin(t*0.13))*pow(0.86,float(k));
        }
        wet+=g*(c*0.5+WIDE(p)*0.9);
    }
    // Exposure follows how full the room already is.
    float full=0;
    for(int k=0;k<9;k++) full+=peak(abs(WIDE(float2(k%3-1,k/3-1)*0.62)))/9;
    wet*=bloom/(0.75+2.6*full);
    float3 result;
    if(now.a>0.5) result=saturate(now.rgb+0.72*tanh(1.5*wet));
    else {
        // The room is behind a solid, with only a breath of it in front.
        float thing=solid(now);
        wet=(1-exp(-1.25*max(0.0,wet*color)))*(1-0.8*thing);
        float3 room=now.rgb*(1-0.45*full*(1-thing));
        result=mix(screen(room,wet),max(now.rgb,wet),min(0.75,full*1.3));
    }
    out.write(float4(mix(now.rgb,result,min(1.0,u[0].z)),now.a),tid);
}

// Where a moving front has passed: 1 between the opening edge and the closing
// one. The second number is the light on the edges.
static float2 front(float place,float open,float shut,float width) {
    float on=open<=0 ? 0:smoothstep(-width,width,open*(1+2*width)-width-place);
    float off=shut<=0 ? 0:smoothstep(-width,width,shut*(1+2*width)-width-place);
    float a=open*(1+2*width)-width-place,b=shut*(1+2*width)-width-place;
    float edge=(open>0.001 && open<0.999 ? exp(-a*a*900):0)+(shut>0.001 && shut<0.999 ? exp(-b*b*900):0);
    return float2(on*(1-off),edge);
}
kernel void invert(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                   constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 p=(float2(tid)+0.5)/u[0].x*2-1;
    float4 now=dry.sample(soft,uv(p));
    float amount=min(1.0,u[1].x),glow=u[1].y,speed=max(0.15,u[1].z),detail=max(0.15,u[1].w);
    float r=length(p),a=atan2(p.x,-p.y)/6.2831853+0.5,t=u[0].y,flip=0,edge=0;
    float3 c=now.rgb;
    float2 f;
    #define ACT(j) float4 s=u[4+j]; if(s.y>0 && s.z<1)
    // Two flips on one pixel cancel, so moving fronts cross like XOR.
    #define FLIP(m) f=m; flip=flip+f.x-2*flip*f.x; edge+=f.y;
    {ACT(0) {FLIP(front(r/1.42,s.y,s.z,0.012))}}
    {ACT(1) {FLIP(front(uv(p).x+0.035*sin(p.y*7+t*2),s.y,s.z,0.012))}}
    {ACT(2) {
        float n=round(9*detail),x=uv(p).x*n;
        FLIP(front(fract(x)*0.62+0.38*floor(x)/n,s.y,s.z,0.03))
    }}
    {ACT(3) {
        float4 v=shards(p*4.2*detail+3);
        FLIP(front(0.55*v.z+0.45*r/1.42,s.y,s.z,0.02))
        edge+=0.7*smoothstep(0.06,0.0,v.w)*f.x*exp(-s.w*1.5);
    }}
    {ACT(4) {
        float2 g=floor(uv(p)*round(10*detail));
        float odd=fmod(g.x+g.y,2);
        FLIP(front(0.6*hash(g)+0.4*(1-uv(p).y),s.y,s.z,0.02))
        // Alternate tiles keep turning over while the note is held.
        float beat=0.5+0.5*sin(s.w*3.1415927*speed-1.5707963);
        flip=mix(flip,1-flip,odd*step(0.5,beat)*f.x);
    }}
    {ACT(5) {FLIP(front(a,s.y,s.z,0.006))}}
    {ACT(6) {
        // Half-beat flips. The first one lands on the note.
        float on=fmod(floor(s.w*2*speed),2)<0.5 ? 1:0;
        FLIP(float2(on*step(0.02,s.x),0))
    }}
    flip*=amount;
    // Around a solid there is nothing, and nothing has no negative.
    bool thing=u[2].w>0.5;
    float3 negative=thing ? max(0.0,solid(now)-c):1-c;
    c=mix(c,negative,flip);
    if(thing) edge*=solid(now);
    float was=max(0.0,now.a),paper=thing ? 0:mix(was,1-was,flip),l=luma(c),kind=thing ? now.a:mix(now.a,1-was,flip);
    float g;
    if((g=u[11].x*amount)>0.002) {
        float3 s=0.5-0.5*cos(c*6.2831853*(0.75+0.65*detail)+float3(0,0.7,1.4)+u[11].w*speed);
        c=mix(c,s*smoothstep(0.0,0.10,mix(peak(c),1.0,paper)),min(1.0,g));
    }
    if((g=u[12].x*amount)>0.002) c=mix(c,hue(c,u[12].w*speed*0.25+r*0.35*detail),min(1.0,g));
    if((g=u[13].x*amount)>0.002) {
        float3 lit=saturate(mix(float3(luma(u[2].rgb)),u[2].rgb,1.7)),dark=hue(lit,-0.16)*0.34;
        float m=smoothstep(0.05,0.95,l+0.06*sin(r*9-t*2*speed));
        float3 duo=mix(dark*smoothstep(0.0,0.22,l),mix(lit,float3(1),smoothstep(0.72,1.0,l)),smoothstep(0.25,0.75,m));
        c=mix(c,duo,min(1.0,g));
    }
    if((g=u[14].x*amount)>0.002) {
        float h=saturate(pow(l,0.75)*1.12+0.05*sin(t*speed*1.4+p.y*4)*step(0.02,l));
        const float3 ramp[6]={float3(0.0),float3(0.13,0.05,0.58),float3(0.78,0.06,0.55),float3(1.0,0.38,0.08),float3(1.0,0.86,0.18),float3(1.0)};
        float at=h*5;
        int step_index=min(4,int(at));
        float3 heat=mix(ramp[step_index],ramp[step_index+1],at-step_index);
        c=mix(c,heat,min(1.0,g));
    }
    if((g=u[15].x*amount)>0.002) {
        float turnover=u[15].w*speed*0.75,mixing=smoothstep(0.35,0.65,fract(turnover));
        int k=int(floor(turnover))%3;
        float push=0.055*detail*sin(3.1415927*fract(turnover));
        float3 s=float3(dry.sample(soft,uv(p+float2(push,0))).r,c.g,dry.sample(soft,uv(p-float2(push,0))).b);
        float3 a0=k==0 ? s.rgb:k==1 ? s.brg:s.gbr,b0=k==0 ? s.brg:k==1 ? s.gbr:s.rgb;
        c=mix(c,mix(a0,b0,mixing),min(1.0,g));
    }
    c+=edge*glow*0.75*mix(u[2].rgb,float3(1),0.4)*(1-paper*0.4);
    float wet=min(1.0,u[0].z);
    out.write(float4(mix(now.rgb,saturate(c),wet),mix(now.a,kind,wet)),tid);
}

kernel void distort(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                    constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float n=u[0].x;
    float2 p=(float2(tid)+0.5)/n*2-1,q=p;
    float4 now=dry.sample(soft,uv(p));
    float t=u[0].y,drive=u[1].x,detail=max(0.15,u[1].y),speed=u[1].z,color=u[1].w;
    float3 base=now.a>0.5 ? ground(dry):float3(0);
    float2 fringe=0,mid=normalize(p+1e-5);
    float r=length(p),g,shine=0;
    if((g=u[6].x*drive)>0.002) {
        // Shockwave: a ring leaves the middle on every hit.
        float age=u[6].w*max(0.2,speed),at=age*1.05;
        float ring=exp(-pow((r-at)*6.5/detail,2.0))*exp(-0.5*age);
        q-=mid*ring*0.26*g*sin((r-at)*8);
        q+=mid*0.02*g*sin(r*26*detail-age*11)*exp(-age);
        fringe+=mid*ring*0.05;shine+=ring*0.16*g;
    }
    if((g=u[7].x*drive)>0.002) {
        // Tear: bands of tape slip sideways and catch again.
        float clock=floor(t*4*max(0.25,speed)),row=floor((q.y+1)*9*detail+hash(float2(clock,2))*5);
        float slip=hash(float2(row,clock)),go=step(0.5,slip);
        float shift=(slip-0.75)*go*1.1*g*exp(-2.2*fract(t*4*max(0.25,speed)));
        q.x+=shift;fringe.x+=0.03*go*g+shift*0.10;
    }
    if((g=min(1.6,u[8].x*drive))>0.002) {
        // Fold: past its limit the picture turns back on itself, twice.
        float2 x=q*(1+g*(0.75+0.25*sin(t*speed)));
        x=abs(fract((x+1)*0.25+0.25*0)-0.5)*4-1;
        x=-x;
        q=mix(q,x,smoothstep(0.0,0.45,g));
    }
    if((g=u[9].x*drive)>0.002) {
        float age=min(6.0,u[9].w*max(0.15,speed)),column=cloud(float2(q.x*3.4*detail,1.7));
        float fall=(column*column*1.5+0.10)*age*0.33*g;
        q.y-=fall*smoothstep(-1.15,0.9,q.y+0.25);
        q.x+=0.05*g*sin(q.y*8+t*speed+column*7);
    }
    if((g=u[10].x*drive)>0.002) {
        // Glass: every pane sees the picture from its own angle.
        float4 v=shards(p*3.6*detail+float2(0,t*0.05*speed));
        float2 tilt=float2(cos(v.z*43),sin(v.z*43));
        q+=(tilt*0.17+v.xy*0.10)*g;
        fringe+=tilt*0.030;shine+=smoothstep(0.05,0.0,v.w)*0.32*min(1.0,g);
    }
    if((g=u[11].x*drive)>0.002) {
        // Split: the halves slide apart and the colors separate.
        float side=sign(p.y+0.0001+0.05*sin(t*speed)),open=0.20*g*(0.8+0.2*sin(t*speed*2));
        q.x+=side*open;q.y-=side*0.02*g;
        fringe+=float2(0.07*side,0.02)*g;
        shine+=exp(-abs(p.y)*90)*0.35*min(1.0,g);
    }
    if((g=u[12].x*drive)>0.002) {
        float w=t*3.1415927*max(0.1,speed);
        q+=0.085*g*float2(sin(p.y*5.2*detail+w)+0.4*sin(p.y*11*detail-w*1.5),cos(p.x*4.6*detail+w*0.8));
    }
    float cell=0;
    if((g=u[5].x*drive)>0.002) {
        float blocks=max(9.0,exp2(floor(7.4-2.3*min(1.6,g)*detail))*1.0);
        cell=min(1.0,g*2);
        q=mix(q,(floor(uv(q)*blocks)+0.5)/blocks*2-1,step(0.02,g));
    }
    fringe+=mid*r*0.012*color;
    fringe*=0.35+color;
    float3 c;
    float4 mids=dry.sample(folded,uv(q));
    c.g=mids.g;
    c.r=dry.sample(folded,uv(q+fringe)).r;c.b=dry.sample(folded,uv(q-fringe)).b;
    float active=0;
    for(int j=0;j<12;j++) active=max(active,u[4+j].x);
    c=mix(mids.rgb,c,min(1.0,active*3));
    if(cell>0) {
        float levels=max(2.0,7-3*min(1.5,u[5].x*drive));
        float2 px=fmod(float2(tid)/max(1.0,n/180),2);
        float d=(fmod(floor(px.x)+2*floor(px.y)*1.5,4)/4-0.375)/levels;
        c=mix(c,floor(saturate(c+d)*levels+0.5)/levels,cell);
    }
    if((g=u[4].x*drive)>0.002) {
        // Crunch: each color is overdriven until it clips, and what is past
        // the limit folds over into bands.
        float3 x=abs(c-base);
        float push=2.5+9*g,bias=0.30-0.10*min(1.5,g);
        float3 hot=0.5+0.5*tanh((x-bias)*push);
        hot*=0.80+0.20*cos(x*(18+22*g)*detail);
        float edge=smoothstep(0.03,0.16,luma(x))*(1-smoothstep(0.16,0.38,luma(x)));
        hot+=mix(u[2].rgb,float3(1,0.25,0.1),0.3)*edge*0.55*(0.4+color);
        hot*=c.g+c.r+c.b>=luma(base)*3 ? 1:-1;
        c=mix(c,base+hot,min(1.0,g*1.4));
    }
    if((g=u[13].x*drive)>0.002) {
        float tick=floor(t*16*max(0.2,speed));
        float s=hash(floor(float2(tid)/max(1.0,n/540*detail))+tick*17.3);
        float line=step(0.965,hash(float2(floor(p.y*70*detail),tick)));
        float3 speck=mix(float3(s),float3(s,hash(float2(s,3)),hash(float2(s,7))),min(1.0,color));
        c=c*(1-0.35*min(1.0,g))+speck*speck*(0.36+1.25*luma(c))*g*0.62+line*g*0.24;
    }
    if((g=min(1.0,u[14].x*(0.5+0.5*drive)))>0.002) {
        // Halftone: three rotated screens, one for each color.
        float cells=46/detail;
        float3 dots;
        for(int k=0;k<3;k++) {
            float angle=0.26+0.52*k*(0.4+color);
            float2 h=turn(p,angle)*cells;
            float2 at=turn((floor(h)+0.5)/cells,-angle);
            float v=pow(saturate(dry.sample(folded,uv(at))[k]),0.62);
            float size=0.72*v;
            dots[k]=smoothstep(size+0.11,size-0.05,length(fract(h)-0.5))*step(0.04,v);
        }
        c=mix(c,dots,g);
    }
    if((g=min(1.0,u[15].x*(0.5+0.5*drive)))>0.002) {
        float2 e=float2(2.1*detail/n*(1+0.8*drive),0);
        float3 x=dry.sample(folded,uv(q)+e.xy).rgb-dry.sample(folded,uv(q)-e.xy).rgb;
        float3 y=dry.sample(folded,uv(q)+e.yx).rgb-dry.sample(folded,uv(q)-e.yx).rgb;
        float3 line=sqrt(x*x+y*y);
        float s=saturate(peak(line)*2.6);
        float3 neon=mix(line/max(0.05,peak(line)),hue(u[2].rgb,0.5*r-t*0.12*speed),min(1.0,0.3+0.5*color))*s+pow(s,4.0)*0.55;
        c=mix(c,now.a>0.5 ? base*(1-neon):neon,g);
    }
    c+=shine*mix(u[2].rgb,float3(1),0.45)*(1-max(0.0,now.a))*mix(1.0,solid(mids),u[2].w);
    out.write(mix(now,float4(saturate(c),mids.a),min(1.0,u[0].z)),tid);
}

// One fold of the picture. Returns where to look, and how close the nearest
// seam is.
static float3 fold(float2 p,float count,float style,constant float4 *u,float strike) {
    float t=u[0].y,zoom=max(0.2,u[1].x)*(1+0.10*strike),spin=u[1].z,wander=u[1].w;
    float2 stroll=wander*0.30*float2(cos(t*0.37),sin(t*0.29));
    float sector=6.2831853/count;
    if(style<0.5) {
        // Copies: that many whole pictures in a circle.
        p=turn(p,-t*0.30*spin);
        float a=atan2(p.y,p.x)+1.5707963,k=floor(a/sector+0.5);
        float half_angle=sector*0.5,size=min(0.56,0.98*sin(half_angle)/(1+sin(half_angle)));
        float2 q=turn(p,-k*sector);
        q-=float2(0,-(0.98-size));
        float edge=abs(a/sector+0.5-floor(a/sector+0.5));
        return float3(q/(size*1.06)/zoom,min(edge,1-edge)*sector*length(p));
    }
    if(style<1.5) {
        p=turn(p,-t*0.22*spin);
        float r=length(p),a=atan2(p.y,p.x)+1.5707963,x=a/sector;
        float m=abs(x-floor(x+0.5))*sector;
        float2 q=r*float2(sin(m),-cos(m));
        q=turn(q,t*0.13*spin);
        return float3((q*0.92+stroll+float2(0,0.16*wander))/zoom,min(m,sector*0.5-m)*r);
    }
    if(style<2.5) {
        float columns=ceil(sqrt(count)),rows=ceil(count/columns);
        float2 grid=float2(columns,rows),x=uv(p)*grid;
        x.x+=0.25*spin*t*(fmod(floor(x.y),2)*2-1)*step(0.01,spin)*0.5;
        float2 cell=floor(x),f=fract(x);
        float2 q=f*2-1;
        if(fmod(abs(cell.x),2)>0.5) q.x=-q.x;
        if(fmod(abs(cell.y),2)>0.5) q.y=-q.y;
        float2 d=min(f,1-f)/grid*2;
        return float3(q/zoom+stroll*0.4,min(d.x,d.y));
    }
    // Tunnel: the same sectors repeat inwards, forever closer.
    float r=max(1e-4,length(p)),a=atan2(p.y,p.x)+1.5707963;
    float step_size=0.52,depth=log(r)/step_size+t*0.45*spin;
    float ring=floor(depth);
    a+=ring*sector*0.5+t*0.15*spin;
    float x=a/sector,m=abs(x-floor(x+0.5))*sector;
    float s=exp((depth-ring-1)*step_size)*1.18;
    float2 q=s*float2(sin(m),-cos(m));
    float seam=min(min(m,sector*0.5-m)*r,min(depth-ring,ring+1-depth)*r*step_size);
    return float3((q+stroll*0.6)/zoom,seam);
}
kernel void symmetry(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                     constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 p=(float2(tid)+0.5)/u[0].x*2-1;
    float4 now=dry.sample(soft,uv(p));
    float3 base=now.a>0.5 ? ground(dry):float3(0);
    float px=2/u[0].x,strike=u[3].x,sweep=atan2(p.x,-p.y)/6.2831853+0.5;
    float4 c=now,bed=float4(base,max(0.0,now.a));
    float light=0;
    for(int k=1;k>=0;k--) {
        float4 s=u[16+k];
        if(s.x<1 || s.w>=1) continue;
        float3 f=fold(p,s.x,s.y,u,k==0 ? strike:0);
        float4 seen=dry.sample(s.y<0.5 ? soft:folded,uv(f.xy));
        if(s.y<0.5) seen=mix(bed,seen,smoothstep(1.0,0.93,max(abs(f.x),abs(f.y))));
        if(s.y>2.5) seen=mix(bed,seen,smoothstep(0.02,0.16,length(p)));
        // The fan opens from the bottom and closes the same way.
        float fan=smoothstep(0.0,0.02,s.z*1.03-sweep)*(1-s.w);
        c=mix(c,seen,fan);
        float seam=smoothstep(px*2.5,0.0,f.z)*u[1].y;
        light=mix(light,seam*(0.13+0.6*strike*(1-k)),fan);
        if(s.z<0.995) light+=exp(-pow((s.z*1.03-sweep)*46,2.0))*0.55*u[1].y*(1-s.w)*smoothstep(0.02,0.2,length(p));
    }
    // The seams of a solid shine on it, not in the empty space between.
    light*=mix(1.0,solid(c),u[2].w);
    c.rgb=saturate(c.rgb+(now.a>0.5 ? -0.5:1.0)*light*mix(u[2].rgb,float3(1),0.35));
    out.write(mix(now,c,min(1.0,u[0].z)),tid);
}

// Mute: every pad says how far gone the instrument is, 0 to 1. The alpha goes
// too, so paper uncovers what is under it.
kernel void mute(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                 constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 p=(float2(tid)+0.5)/u[0].x*2-1,q=p;
    float4 now=dry.sample(soft,uv(p)),c=now;
    float edge=0.01+0.30*u[1].z,left=1,a;
    if((a=u[14].x)>0) {
        q=p/max(0.001,1-a);
        c=dry.sample(soft,uv(q))*step(max(abs(q.x),abs(q.y)),1.0)*step(a,0.999);
    }
    for(int j=0;j<7;j++) left*=1-u[4+j].x;
    // What is below the level is gone. At 1 nothing is left, at 0 all of it.
    #define EAT(place,e) left*=smoothstep(-(e),(e),(place)-a*(1+2*(e))+(e));
    if((a=u[11].x)>0) {
        float cells=mix(220.0,7.0,saturate(u[1].w/1.5));
        float grain=mix(hash(floor(uv(p)*cells)),noise(uv(p)*cells),0.6);
        EAT(saturate(grain),edge*0.4)
    }
    if((a=u[12].x)>0) EAT(1-length(p)/1.42,edge)
    if((a=u[13].x)>0) EAT(uv(p).x,edge)
    if((a=u[15].x)>0) {
        float3 base=c.a>0.5 ? ground(dry):float3(0);
        EAT(saturate(peak(abs(c.rgb-base))),edge*0.5)
    }
    out.write(mix(now,c*left,min(1.0,u[0].z)),tid);
}

// Clones: the instrument as cards in space. place is the middle and half the
// size, turn a quaternion, look the brightness, the hue and whether the card
// turns with the structure, and how much it covers what is behind it. view is
// the eye's distance, how far the structure has unfolded, 1 for paper or -1
// for a solid, and round.
struct CloneCard {float4 place,turn,look;};
struct CardOut {float4 at [[position]];float2 p;float gain [[flat]],hue [[flat]],cover [[flat]];};
constexpr sampler sized(filter::linear,mip_filter::linear,address::clamp_to_edge);
static float3 spun(float4 q,float3 v) {return v+2*cross(q.xyz,cross(q.xyz,v)+q.w*v);}
vertex CardOut cloneCard(uint corner [[vertex_id]],uint i [[instance_id]],constant CloneCard *cards [[buffer(0)]],
                         constant float4 &view [[buffer(1)]]) {
    CloneCard c=cards[i];
    float2 p=float2(corner&1,corner>>1)*2-1;
    float3 arm=float3(p*c.place.w,0);
    float3 at=c.place.xyz+(c.look.z>0.5 ? spun(c.turn,arm):arm);
    float w=view.x-at.z;
    CardOut o;
    o.at=float4(at.xy*view.x,0.5*w,w);
    o.p=float2(p.x,-p.y);o.gain=c.look.x;o.hue=c.look.y;o.cover=c.look.w;
    return o;
}
fragment float4 clonePicture(CardOut in [[stage_in]],texture2d<float> t [[texture(0)]],constant float4 &view [[buffer(1)]]) {
    float4 seen=t.sample(sized,uv(in.p),bias(-0.7));
    float3 c=seen.rgb;
    // No copy shows the frame of its picture. Round ones are little globes.
    float frame=max(abs(in.p.x),abs(in.p.y));
    float cut=mix(1.0,view.w>0.5 ? smoothstep(1.0,0.80,length(in.p)):smoothstep(1.0,0.88,frame),view.y);
    float body=max(smoothstep(0.03,0.40,peak(abs(c)))*in.cover,seen.a*step(0.001,in.cover))*cut;
    if(abs(in.hue)>0.001) c=view.z>0.5 ? tinted(c,in.hue):hue(c,in.hue);
    return float4(c*cut*in.gain,saturate(body));
}
kernel void cloneSource(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                        uint2 tid [[thread_position_in_grid]]) {
    float4 c=dry.read(tid);
    out.write(float4(c.a>0.5 ? c.rgb-ground(dry):c.rgb,solid(c)),tid);
}
kernel void cloneFinish(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                        texture2d<float> stage [[texture(2)]],constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float4 now=dry.read(tid),all=stage.read(tid);
    float3 c=all.rgb;
    if(now.a>0.5) c=saturate(ground(dry)+c);
    else {
        // Where many copies meet, keep the color and let only the very
        // brightest turn white.
        float top=peak(c),held=top<0.7 ? top:0.7+0.3*(1-exp(-(top-0.7)/0.3));
        float3 full=mix(c*held/max(top,1e-4),float3(1),0.45*smoothstep(1.3,5.0,top));
        c=mix(saturate(c),full,u[1].y);
    }
    out.write(mix(now,float4(c,u[1].z<-0.5 ? -all.a:now.a),min(1.0,u[0].z)),tid);
}
