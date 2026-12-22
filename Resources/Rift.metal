#include <metal_stdlib>
using namespace metal;

// Rift bends a finished picture. Everything here runs backwards: for a point
// on the screen, find the point of the picture that has been moved there.
// The uniforms are laid out in RiftFrame, in Rift.swift.
constexpr sampler film(filter::linear,mip_filter::linear,address::mirrored_repeat);
constexpr sampler still(filter::linear,address::clamp_to_edge);

static uint mixbits(uint x) {
    x^=x>>16;x*=0x7feb352du;x^=x>>15;x*=0x846ca68bu;return x^(x>>16);
}
static float chance(int a,int b,int c) {
    return float(mixbits(uint(a)*0x9e3779b9u+mixbits(uint(b)*0x85ebca6bu+mixbits(uint(c)+0x2545f491u)))>>8)/16777216.0;
}
static float2 turn(float2 p,float a) {float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}

struct Bend {
    float2 at;      // where in the picture
    float2 smear;   // how far its colors spread, and which way
    float gain;     // light kept
    float3 glow;    // light added
    float edge;     // 1 in a torn or scrambled cell
    int code;       // what a scrambled cell does to its colors
};

// A share of the blocks in a three-level grid jump elsewhere.
static void scramble(thread Bend &b,float share,int seed,float reach) {
    if(share<=0) return;
    for(int level=0;level<3;level++) {
        float size=0.5*reach/float(1<<level);
        float2 cell=floor((b.at+1)/float2(size*(level==1 ? 2.0:1.0),size*(level==2 ? 0.5:1.0)));
        int x=int(cell.x)+level*64,y=int(cell.y);
        if(chance(x,y,seed)>=share*(0.30+0.16*level)) continue;
        float2 jump=float2(chance(x,y,seed+11),chance(x,y,seed+23));
        float kind=chance(x,y,seed+37);
        if(kind<0.24) {
            // Coarse pixels.
            float grain=size/6;
            b.at=(floor(b.at/grain)+0.5)*grain;
        }
        b.at+=(floor(jump*8)-3.5)/8*float2(0.9,0.35);
        b.edge=1;
        // Only small blocks turn negative. Large ones would flash white.
        b.code=kind<0.24 ? 0:kind<0.50 ? 1:kind<0.62 ? (level==2 ? 2:1):kind<0.76 ? 3:0;
        return;
    }
}

static Bend bend(float2 p,constant float4 *u) {
    Bend b;
    b.at=p;b.smear=0;b.gain=1;b.glow=0;b.edge=0;b.code=0;
    float3 tone=u[7].rgb;
    float reach=max(0.25,u[6].w);

    // Tape tears: bands slip sideways and the picture rolls.
    float tear=u[4].x;
    if(tear>0.001) {
        int tick=int(u[4].y);
        b.at.y+=u[4].z;
        int wide=int(floor(b.at.y*4.5+chance(tick,3,1)*4)),fine=int(floor(b.at.y*38));
        float h=chance(wide,tick,5),k=chance(fine,tick,7);
        float slip=(h>0.42 ? (chance(wide,tick,9)-0.5)*1.25:0)+(k>0.72 ? (k-0.86)*1.4:0);
        b.at.x+=tear*slip;
        b.smear.x+=tear*(0.025+0.07*step(0.42,h));
        b.edge=max(b.edge,tear*step(0.42,h)*0.5);
    }
    if(u[4].w>0.001) {
        float h=chance(int(floor(p.y*6.5+0.3)),17,5);
        b.at.x+=u[4].w*(h-0.5)*0.55*step(0.35,h);
    }
    scramble(b,u[3].x,int(u[3].y),reach);
    scramble(b,u[3].z,int(u[3].w),reach);

    // Cuts. The newest is the outermost.
    for(int i=0;i<6;i++) {
        float4 c=u[13+i];
        if(abs(c.z)<0.0005) continue;
        float2 n=float2(cos(c.x),sin(c.x));
        float d=dot(b.at,n)-c.y,s=d<0 ? -1:1;
        float inside=abs(d)-c.w;
        b.glow+=tone*exp(-abs(inside)*70)*min(1.0,abs(c.z)*5);
        if(inside<0) b.gain*=0.03;
        b.at-=s*(c.z*float2(-n.y,n.x)+c.w*n);
    }

    // A picture inside the picture, without end.
    float box=u[6].x;
    if(box>0.01) {
        float full=0.62;
        b.at=turn(b.at,-u[6].z*u[6].y)*pow(full,u[6].y);
        for(int i=0;i<11;i++) {
            float2 q=turn(b.at,u[6].z);
            float m=max(abs(q.x),abs(q.y));
            float rim=abs(m-box)/box;
            b.glow+=tone*exp(-rim*85)*0.65*smoothstep(0.02,0.3,box);
            if(m>=box) break;
            b.at=q/box;
        }
    }

    // Wring the picture like a cloth. Its back shows where it turns over.
    float wring=u[5].y;
    if(abs(wring)>0.001) {
        float a=wring*(b.at.y*2.7+0.35*sin(b.at.y*3+u[5].z)*wring);
        float c=cos(a),s=sin(a),k=c-0.36*b.at.x*s;
        float x=b.at.x/(abs(k)<0.02 ? (k<0 ? -0.02:0.02):k);
        float over=saturate((abs(x)-1)*40)*min(1.0,abs(wring)*4);
        b.gain*=mix(1.0,0.32+0.68*abs(c),min(1.0,abs(wring)*2))*(1-over);
        b.glow+=tone*pow(saturate(1-abs(c-0.35*s)),10)*0.5*(1-over)*min(1.0,abs(wring));
        b.smear.x+=0.03*s*abs(wring);
        b.at.x=mix(b.at.x,x,min(1.0,abs(wring)*6));
    }

    // Whirl about the middle.
    float whirl=u[5].x;
    if(abs(whirl)>0.0005) {
        float r2=dot(b.at,b.at),f=exp(-r2*2.3/(reach*reach));
        b.at=turn(b.at,whirl*4.6*f);
        b.smear+=float2(-b.at.y,b.at.x)*whirl*f*0.17;
    }

    // Glass balls.
    for(int i=0;i<12;i++) {
        float4 c=u[19+i];
        if(c.z<0.002 || c.w<0.002) continue;
        float2 d=(b.at-c.xy)/c.z;
        float l=length(d);
        if(l>=1) continue;
        float l2=l*l,rim=l2*l2*l2;
        float2 through=c.xy+d*c.z*(0.34+0.34*l2+1.5*rim*rim);
        b.at=mix(b.at,through,c.w);
        b.smear+=d*(0.02+0.10*rim)*c.w;
        float shine=exp(-dot(d-float2(-0.42,-0.48),d-float2(-0.42,-0.48))*70);
        b.glow+=((0.55*rim*rim+0.10*rim)*mix(tone,float3(1),0.45)+shine*0.85)*c.w;
        b.gain*=1-0.45*rim*c.w;
        break;
    }

    // Shock fronts push the picture ahead of them.
    for(int i=0;i<4;i++) {
        float4 c=u[9+i];
        if(c.y<0.001) continue;
        float r=length(b.at),x=(r-c.x)/c.z,e=exp(-x*x);
        float2 out=r>1e-4 ? b.at/r:float2(0,0);
        b.at-=out*min(r*0.9,c.y*e);
        b.smear+=out*c.y*e*0.34;
        b.glow+=mix(tone,float3(1),0.4)*c.w*(0.75*exp(-x*x*16)+0.12*e);
    }

    // Blow up, or fall in.
    float swell=u[1].z;
    if(abs(swell)>0.0005) {
        float r2=dot(b.at,b.at),f=swell*exp(-r2*1.5/(reach*reach));
        float2 was=b.at;
        b.at*=swell>0 ? 1-min(0.93,0.90*f):1-1.3*f;
        b.smear+=(was-b.at)*0.13;
    }
    float pull=u[1].x;
    if(pull>0.0005) {
        float r=max(length(b.at),1e-4),x=r/reach;
        float2 out=b.at/r;
        float fall=pull*0.92*reach*exp(-x*1.75),swirl=u[1].y*exp(-x*2.7);
        b.at=turn(out,swirl)*(r+fall);
        // Nothing returns from inside the horizon. Light piles up around it.
        float hole=0.235*pull*reach,edge=r-hole;
        b.gain*=smoothstep(-0.012,0.012,edge)*(1+1.1*pull*exp(-max(0.0,edge)*13));
        b.glow+=mix(tone,float3(1,0.93,0.82),0.35)*pull*
            (1.15*exp(-abs(edge-0.012)*95)+0.30*exp(-abs(edge)*17)*step(0.0,edge)*(0.65+0.35*sin(3*atan2(out.y,out.x)+u[1].w)));
        b.smear+=out*fall*0.20;
    }else if(pull<-0.0005) {
        float r2=dot(b.at,b.at);
        b.at*=1+min(0.85,1.15*-pull)*-exp(-r2*2/(reach*reach));
    }
    b.at*=u[5].w;
    b.smear*=u[8].x;
    return b;
}

// Where one color of the split picture lands: red one way, blue the other.
static float2 part(float2 q,float way,constant float4 *u) {
    return turn(q,way*u[2].x)*(1+way*u[2].y)+way*u[2].zw;
}
static float3 fetch(texture2d<float> picture,float2 q,float lod,constant float4 *u,bool split) {
    if(!split) return picture.sample(film,q*0.5+0.5,level(lod)).rgb;
    return float3(picture.sample(film,part(q,1,u)*0.5+0.5,level(lod)).r,
                  picture.sample(film,q*0.5+0.5,level(lod)).g,
                  picture.sample(film,part(q,-1,u)*0.5+0.5,level(lod)).b);
}

kernel void bendPicture(texture2d<float,access::write> out [[texture(0)]],texture2d<float> picture [[texture(1)]],
                        texture2d<float> glass [[texture(2)]],constant float4 *u [[buffer(0)]],
                        uint2 tid [[thread_position_in_grid]]) {
    float n=u[0].x,px=2/n;
    float2 at=float2(tid)*px-1;
    bool split=abs(u[2].x)+abs(u[2].y)+abs(u[2].z)+abs(u[2].w)>1e-4;
    Bend b[4];
    for(int i=0;i<4;i++) b[i]=bend(at+px*(float2(i&1,i>>1)*0.5+0.25),u);
    // The smaller step on each axis ignores the jump across a cut.
    float side=min(length(b[1].at-b[0].at),length(b[3].at-b[2].at)),down=min(length(b[2].at-b[0].at),length(b[3].at-b[1].at));
    float lod=clamp(log2(max(1e-4,max(side,down)*2/px)),0.0,6.0);
    int look=int(u[0].z);
    float power=u[8].y;
    float3 total=0;
    for(int i=0;i<4;i++) {
        float2 q=b[i].at;
        float3 c;
        if(length(b[i].smear)*n<1) c=fetch(picture,q,lod,u,split);
        else {
            // Seven steps from red to violet along the smear.
            float3 sum=0,weight=0;
            for(int k=0;k<7;k++) {
                // Each of the four samples starts at its own place, so the
                // steps blend instead of leaving separate images.
                float s=(float(k)+(float(i)-1.5)/4)/3-1;
                float3 w=max(0.0,1-abs(float3(s+0.67,s,s-0.67))/float3(0.72,0.62,0.72));
                sum+=w*fetch(picture,q+b[i].smear*s,lod+0.5,u,split);weight+=w;
            }
            c=sum/weight;
        }
        if(b[i].code==1) c=c.gbr;
        else if(b[i].code==2) c=1-c;
        else if(b[i].code==3) c=float3(dot(c,float3(0.3,0.6,0.1)))*u[7].rgb*1.6;
        if(look==1 && power>0.001) {
            // Neon: outlines of the bent picture catch the voice color.
            float e=1.6/n*2;
            float3 l=float3(0.3,0.6,0.1);
            float gx=dot(fetch(picture,q+float2(e,0),lod,u,false)-fetch(picture,q-float2(e,0),lod,u,false),l);
            float gy=dot(fetch(picture,q+float2(0,e),lod,u,false)-fetch(picture,q-float2(0,e),lod,u,false),l);
            float line=saturate(length(float2(gx,gy))*2.4);
            float3 vivid=u[7].rgb*u[7].rgb;vivid=vivid*vivid/max(0.05,max(vivid.r*vivid.r,max(vivid.g*vivid.g,vivid.b*vivid.b)));
            c=mix(c,c*0.30+mix(vivid,float3(1),line*line*0.30)*line*1.55,power);
        }
        total+=c*b[i].gain+b[i].glow*u[8].z;
    }
    total/=4;
    if(look==2 && power>0.001) {
        // Tape: scan lines, a little noise and soft blacks.
        float y=(float(tid.y)+0.5)/n;
        float line=0.80+0.20*sin(y*540*3.14159);
        float speck=chance(int(tid.x*540/uint(n)),int(tid.y*540/uint(n)),int(u[0].w)&65535)-0.5;
        total=mix(total,(total*float3(1.06,0.98,1.03)+0.022)*line+speck*0.13,power);
    }
    total+=u[7].rgb*u[8].w*0.10;
    // Panes of the picture that a crash broke lie over all this.
    float4 shard=u[0].y>0.5 ? glass.read(tid):float4(0);
    total=total*(1-shard.a)+shard.rgb;
    float3 dry=picture.read(tid).rgb;
    out.write(float4(saturate(mix(dry,total,u[7].w)),1),tid);
}

// With no other instrument on stage, Rift bends a test card of its own.
static float rule(float d,float w,float px) {return saturate((w-abs(d))/px+0.5);}
kernel void testCard(texture2d<float,access::write> out [[texture(0)]],constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float n=float(out.get_width()),px=2/n;
    float2 p=(float2(tid)+0.5)*px-1;
    float3 tone=u[7].rgb;
    float r=length(p);
    float3 c=float3(0.030,0.034,0.050)+tone*0.05*exp(-r*r*2);
    float2 minor=abs(fract(p*10+0.5)-0.5)/10,major=abs(fract(p*2.5+0.5)-0.5)/2.5;
    c+=tone*0.17*max(rule(minor.x,0.0012,px),rule(minor.y,0.0012,px));
    c+=tone*0.42*max(rule(major.x,0.0024,px),rule(major.y,0.0024,px));
    // Checks and color patches make every kind of damage readable.
    float2 cell=floor(p*5);
    float inside=step(max(abs(p.x),abs(p.y)),0.6);
    if(inside>0 && (int(cell.x)+int(cell.y))%2 != 0) {
        float a=atan2(cell.y+0.5,cell.x+0.5);
        float3 hue=0.5+0.5*cos(a+float3(0,2.1,4.2));
        c=mix(c,hue*mix(float3(1),tone,0.35)*0.62,smoothstep(0.78,0.74,r));
    }
    c=mix(c,float3(0.93),rule(r-0.76,0.006,px));
    c=mix(c,tone,rule(r-0.90,0.0025,px));
    c=mix(c,float3(0.93),rule(r-0.12,0.005,px));
    out.write(float4(saturate(c),1),tid);
}

// One pane of broken glass carries its piece of the frozen picture.
struct Corner {float4 place,face;}; // clip position; u, v, distance to the edge, light
struct Pane {
    float4 position [[position]];
    float2 at;
    float edge,light;
    float fade [[flat]];
};
vertex Pane throwPane(uint v [[vertex_id]],constant Corner *list [[buffer(0)]],constant float4 &glass [[buffer(1)]]) {
    Corner c=list[v];
    Pane p;
    p.position=float4(c.place.xy,0.5*c.place.w,c.place.w);
    p.at=c.face.xy;p.edge=c.face.z;p.light=c.face.w;p.fade=glass.w;
    return p;
}
fragment float4 paintPane(Pane p [[stage_in]],constant float4 &glass [[buffer(1)]],texture2d<float> picture [[texture(0)]]) {
    float3 c=picture.sample(still,p.at*0.5+0.5).rgb;
    float w=max(fwidth(p.edge),1e-4);
    // A bright bevel round each pane, and a sheen as it tumbles.
    float bevel=saturate(1-p.edge/(w*1.5));
    float broken=saturate(p.light*3);
    c=c*(1+0.55*p.light)+0.16*max(0.0,p.light-0.45);
    c+=mix(float3(1),glass.rgb,0.45)*bevel*(0.16+0.60*broken);
    return float4(saturate(c),1)*p.fade;
}
