#include <metal_stdlib>
using namespace metal;
// Pop: twelve flat shapes in a few loud colors. No light and no shading. Shapes
// step on the beat, open from their middle and leave through a hole in it.
//
// s[0] size, beat, voices, mixed      s[1] count, line, palette, gain
// s[2] lane color, first ink          s[4...] four rows for each voice:
//   kind, open, shut, age / center, radius / not used
constant float TAU=6.2831853;

struct Page {float t,count,line,look;float3 lane;int first;float px;};
static float2 turn(float2 p,float a) {float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
// Moves early in each beat, overshoots a little and rests.
static float strut(float x) {float o=min(1.0,fract(x)/0.55)-1;return floor(x)+1+2.4*o*o*o+1.4*o*o;}
static float sprung(float a) {return 1-exp(-a*7)*cos(a*13);}
static int wrap(int i,int n) {return ((i%n)+n)%n;}
static float3 ink(int i,thread const Page &g) {
    const float3 candy[6]={float3(1.00,0.20,0.52),float3(1.00,0.82,0.16),float3(0.07,0.80,0.76),float3(0.38,0.16,0.86),float3(1.00,0.46,0.12),float3(1.00,0.95,0.88)};
    const float3 night[6]={float3(0.10,0.06,0.28),float3(1.00,0.16,0.60),float3(0.16,0.86,1.00),float3(0.27,0.12,0.62),float3(1.00,0.86,0.26),float3(0.46,0.26,1.00)};
    if(g.look<0.5) return candy[wrap(i+g.first,6)];
    if(g.look<1.5) return night[wrap(i+g.first,6)];
    // Black, white, voice, black, voice, white: neighbors always differ.
    int k=wrap(i,6);return k==2 || k==4 ? g.lane:k==0 || k==3 ? float3(0.04,0.04,0.05):float3(0.97,0.96,0.93);
}
static float3 lay(float3 under,float3 over,float d,float w) {return mix(under,over,saturate(0.5-d/w));}
static float hexagon(float2 p) {p=abs(p);return max(p.x,dot(p,float2(0.5,0.8660254)));}
static float three(float2 p) {p.x=abs(p.x);return max(dot(p,float2(0.8660254,0.5)),-p.y);}
static float tip(float2 p,float n,float inner) {
    // How far out a point lies on a star of n points, from 0 to 1 at its edge.
    float a=TAU/(2*n),at=atan2(p.x,-p.y);at=abs(fract(at/(2*a)+0.5)-0.5)*2*a;
    float2 q=length(p)*float2(sin(at),cos(at)),in=inner*float2(sin(a),cos(a)),e=in-float2(0,1),m=float2(-e.y,e.x);
    return dot(q,m)/dot(float2(0,1),m);
}
static float petal(float2 p,float n,float deep) {
    float a=atan2(p.y,p.x);return length(p)/(1-deep+deep*pow(abs(cos(a*n*0.5)),0.75));
}

// The outline of each shape: below 1 is inside.
static float edge(int kind,float2 p,float t) {
    switch(kind) {
    case 2:return hexagon(turn(p,0.12*sin(t*0.7)))/0.92;
    case 3:return tip(turn(p,0.10*sin(t*0.9)),5,0.52);
    case 4:return petal(p,8,0.22);
    case 5:return max(abs(p.x),abs(p.y))/0.80;
    case 7:return (abs(p.x)+abs(p.y))/1.06;
    case 8:{float2 q=abs(p);return (length(float2(q.x,q.y+0.62))/1.18);}
    case 9:return three(float2(p.x,0.26-p.y))/0.56;
    default:return length(p);
    }
}
static float3 fill(int kind,float2 p,float age,thread const Page &g) {
    float t=g.t,w=g.px,s=strut(t),kick=exp(-fract(t)*5);float3 c;
    switch(kind) {
    case 0: {
        // Polka dots on a spiral that never reaches the middle.
        float r=max(length(p),1e-4),a=atan2(p.y,p.x);
        float n=max(5.0,round(11*g.count)),k=n/TAU;
        float2 q=float2(a*k,log(r)*k-s*0.5);q.x+=q.y*0.5+t*0.12;
        float row=round(q.y);float2 near=0;float d=9;
        // Rows lean, so the nearest dot may be in the row next door.
        for(int j=-1;j<2;j++) {
            float y=row+j,x=a*k+y*0.5+t*0.12;float id=round(x);
            float e=length(float2(x-id,(q.y-y)));if(e<d) {d=e;near=float2(id,y);}
        }
        int color=int(near.y);w*=k/r;
        c=ink(0,g);
        float size=0.40*g.line+0.06*sin(near.y*1.3+t*3);size=min(size,0.49);
        c=lay(c,ink(wrap(color,3)+1,g),d-size,w);
        return lay(c,ink(5,g),d-size*0.42*(1+0.5*kick),w);
    }
    case 1: {
        // A field of targets. A wave from the middle makes them swell.
        float n=max(3.0,round(4.5*g.count));float2 q=turn(p,0.7854)*n*0.62;
        float2 id=round(q),l=q-id;float far=length(id),d=length(l);w*=n*0.62;
        float swell=0.30+0.17*sin(far*1.5-t*TAU*0.5),odd=wrap(int(id.x+id.y),2);
        c=ink(3,g);
        c=lay(c,ink(odd>0 ? 0:2,g),d-min(0.49,swell*1.05*g.line),w);
        c=lay(c,ink(1,g),d-min(0.35,swell*0.68),w);
        return lay(c,ink(odd>0 ? 2:0,g),d-swell*0.32,w);
    }
    case 2: {
        // Hexagons inside hexagons. Each beat pushes a new one out.
        c=ink(0,g);int n=int(clamp(10*g.count,4.0,18.0));
        for(int i=0;i<n;i++) {
            float k=i-fract(s),size=0.94*pow(0.80,k);int id=i+int(floor(s));
            float2 q=turn(p,0.12*sin(t*0.7)+0.17*k*sin(t*0.35));
            float d=hexagon(q)-size;c=lay(c,ink(id,g),d,w);
            c=lay(c,ink(id+3,g),abs(d+0.10*size)-0.018*size*g.line,w);
        }
        return c;
    }
    case 3: {
        // Stars inside stars. Every other one turns the other way.
        c=ink(3,g);int n=int(clamp(7*g.count,3.0,14.0));
        for(int i=0;i<n;i++) {
            float k=i-fract(s),size=pow(0.74,k);int id=i+int(floor(s));
            float swing=(wrap(id,2)==0 ? 1:-1)*0.20*sin(t*1.57)*min(1.0,max(k,0.0));
            float d=(tip(turn(p,swing+0.10*sin(t*0.9))/size,5,0.52)-1)*size*0.8;
            c=lay(c,ink(id*2+1,g),d,w);c=lay(c,ink(id*2+4,g),abs(d+0.055*size)-0.020*size*g.line,w);
        }
        return c;
    }
    case 4: {
        // Petals over petals, with a face-on middle.
        c=ink(0,g);int n=int(clamp(6*g.count,3.0,11.0));float petals=8;
        for(int i=0;i<n;i++) {
            float size=1-float(i)/n*0.78;size*=1+0.05*sin(t*TAU*0.5-i*0.8);
            float d=(petal(turn(p,i*TAU/16+(i%2==0 ? 1:-1)*0.10*s)/size,petals,0.24)-1)*size;
            c=lay(c,ink(i+int(floor(s)),g),d,w);c=lay(c,ink(5,g),abs(d+0.035)-0.007*g.line,w);
        }
        float r=length(p);c=lay(c,ink(1,g),r-0.17*(1+0.25*kick),w);
        return lay(c,ink(3,g),r-0.09,w);
    }
    case 5: {
        // Op-art stripes with a ball rolling underneath.
        float2 ball=0.34*float2(cos(t*0.8),sin(t*1.1)),d=p-ball;float r=length(d),in=smoothstep(0.70,0.0,r);
        float2 q=p-d*in*0.72;float n=7*g.count;
        float y=q.y*n+0.55*sin(q.x*3.4+t*1.6)+s*0.5,f=abs(fract(y)-0.5)-0.25*g.line;
        int id=int(floor(y));w*=n*1.3;
        c=lay(ink(g.look>1.5 ? 0:3,g),ink(g.look>1.5 ? 1:wrap(id,2)==0 ? 0:1,g),f,w);
        return c;
    }
    case 6: {
        // Rings from three stones. Where they cross, the colors swap.
        float n=3.6*g.count;int odd=0;float near=9;
        for(int k=0;k<3;k++) {
            float a=t*0.35+k*TAU/3;float x=length(p-0.42*float2(cos(a),sin(a)))*n-s*0.5,f=fract(x);
            odd+=int(f<0.5*g.line);near=min(near,min(abs(f-0.5*g.line),min(f,1-f)));
        }
        float sharp=saturate(near/(w*n)+0.5);
        return mix(ink(3,g),mix(ink(3,g),ink(odd%2==1 ? (odd>2 ? 1:0):(odd==2 ? 2:3),g),1),sharp);
    }
    case 7: {
        // Zigzags climb one step on every beat.
        float n=4.2*g.count,x=p.x*n*0.8,z=abs(fract(x*0.5)-0.5)*2,y=(p.y*n+z*1.05)+s;int id=int(floor(y));
        float f=fract(y);w*=n*1.45;
        c=mix(ink(id-1,g),ink(id,g),saturate(f/w+0.5));
        return lay(c,ink(5,g),abs(f-0.5)-0.09*g.line,w);
    }
    case 8: {
        // An eye. It looks round in jumps and blinks every fourth beat.
        float2 gaze=float2(sin(floor(t)*2.4+1),0.6*cos(floor(t)*3.7)),from=float2(sin((floor(t)-1)*2.4+1),0.6*cos((floor(t)-1)*3.7));
        float2 at=0.20*mix(from,gaze,saturate(sprung(fract(t))));
        float2 d=p-at;float r=length(d),a=atan2(d.y,d.x),iris=0.40;
        c=ink(5,g);
        c=lay(c,ink(3,g),r-iris-0.045,w);
        float rays=round(14*g.count),wave=sin(a*rays+t*2);
        c=lay(c,ink(2,g),r-iris,w);
        c=lay(c,ink(0,g),r-iris*(0.80+0.10*wave),w);
        c=lay(c,ink(1,g),r-iris*(0.62+0.08*sin(a*rays-t*3)),w);
        c=lay(c,float3(0.07,0.03,0.11),r-0.155*(1+0.35*kick),w);
        c=lay(c,float3(1),length(d-float2(0.085,-0.10))-0.048*g.line,w);
        // Lids: two arcs that close on the middle.
        float beat=t-4*floor(t/4),shut=exp(-pow((beat-3.8)*6,2.0)),lid=0.60*(1-shut);
        float up=lid-(abs(p.y)+0.62*p.x*p.x*(1-shut)-0.02);
        c=lay(c,ink(0,g),up,w);
        return lay(c,ink(1,g),abs(up)-0.022,w);
    }
    case 9: {
        // Triangles in triangles, cut in four again and again. Beats deal new colors.
        float2 q=float2(p.x,0.26-p.y)/0.56;int levels=int(clamp(2.6*g.count+0.5,1.0,5.0)),id=0;float line=9,scale=0.56;
        for(int i=0;i<levels;i++) {
            // Corners sit at (0,2), (±1.732,-1); the middle one hangs upside down.
            float a=q.y,b=dot(q,float2(0.8660254,-0.5)),e=dot(q,float2(-0.8660254,-0.5));
            float2 to=0;int piece=0;
            if(a>0.5) {to=float2(0,1);piece=1;}else if(b>0.5) {to=float2(0.8660254,-0.5);piece=2;}else if(e>0.5) {to=float2(-0.8660254,-0.5);piece=3;}
            line=min(line,min(abs(a-0.5),min(abs(b-0.5),abs(e-0.5)))*scale);
            q=(q-to)*2*(piece==0 ? -1:1);scale*=0.5;id=id*5+piece+1;
        }
        c=ink(id+id/5+(id/25)*2+int(floor(t))*(id%3+1),g);
        return lay(c,ink(5,g),line-0.010*g.line,w);
    }
    case 10: {
        // A checkerboard on a ball, which hops along on the beat.
        float r=length(p);float bulge=r<0.999 ? asin(min(r,0.999))/max(r,1e-4)*0.6366:1;
        float2 q=turn(p,0.35)*bulge*(3.0*g.count);q+=float2(s,s*0.5)*0.5;w*=3.0*g.count*(1+2*pow(r,6.0));
        float2 f=abs(fract(q)-0.5),e=0.5-f;int2 id=int2(floor(q));int odd=wrap(id.x+id.y,2);
        c=ink(odd==0 ? 3:1,g);float3 other=ink(odd==0 ? 1:3,g);
        c=mix(mix(c,other,0.5),c,saturate(min(e.x,e.y)/w));
        float dot_=length(fract(q)-0.5)-0.20*g.line*(1+0.35*kick);
        return lay(c,ink(odd==0 ? 0:2,g),dot_,w);
    }
    default: {
        // Rays wind into a spiral and unwind. Rings step through them.
        float r=max(length(p),1e-3),a=atan2(p.y,p.x),n=max(4.0,round(12*g.count));
        float bend=1.6*sin(t*0.5),x=(a+bend*log(r)+0.26*s)/TAU*n,band=floor(r*3.2);
        float f=fract(x),d=min(f,1-f),half_=abs(f-0.5);int id=int(floor(x))+int(band);
        c=ink(wrap(id,2)==0 ? 0:1,g);c=mix(ink(3,g),c,saturate((0.5*g.line-half_)*r*TAU/n/w*0.9+0.5));
        d=length(p);c=lay(c,ink(2,g),d-0.27*(1+0.18*kick),w);c=lay(c,ink(1,g),d-0.19,w);
        return lay(c,ink(3,g),d-0.10*(1+0.5*kick),w);
    }
    }
}
static float4 page(float2 p,constant float4 *u,float px) {
    float4 out=0;
    for(int k=0;k<int(u[0].z);k++) {
        constant float4 *v=u+4+4*k;float size=v[1].w;
        if(size<0.004) continue;
        int kind=int(v[0].x+0.5);float2 q=p-v[1].xy;
        if(dot(q,q)>size*size*1.7) continue;
        q/=size;
        Page g={u[0].y,u[1].x,u[1].y,u[1].z,u[2].rgb,int(u[2].w)+(kind*5)%6,px/size};
        float d=edge(kind,q,g.t),w=g.px*1.3,line=0.045;
        // Leaving: a hole opens in the middle until only the outline is left.
        float hole=v[0].z*1.08,in=saturate((1-d)/w+0.5)*(hole>0.001 ? saturate((d-hole)/w+0.5):1);
        if(in<=0) continue;
        float3 c=fill(kind,q,v[0].w,g);
        c=lay(c,ink(kind==8 ? 3:5,g),1-line-d,w);
        c=mix(c,float3(1),0.55*exp(-v[0].w*9)*step(0.0,v[0].w));
        out=float4(c*in,in)+out*(1-in);
    }
    return out;
}
kernel void print(texture2d<float,access::write> out [[texture(0)]],texture2d<float> under [[texture(1)]],constant float4 *u [[buffer(0)]],uint2 id [[thread_position_in_grid]]) {
    float n=out.get_width();float4 c=0;
    for(int k=0;k<4;k++) c+=page((float2(id)+float2(k==0 ? 0.375:k==1 ? 0.875:k==2 ? 0.125:0.625,k==0 ? 0.125:k==1 ? 0.375:k==2 ? 0.625:0.875))/n*2-1,u,1.2/n)*0.25;
    c*=min(1.0,u[1].w);
    // u[0].w: 0 alone, 1 over a picture, 2 as a layer that says what it hides.
    float3 base=u[0].w>0.5 && u[0].w<1.5 ? under.read(id).rgb*(1-c.a):float3(0);
    out.write(float4(saturate(base+c.rgb),u[0].w>1.5 ? -c.a:1),id);
}
