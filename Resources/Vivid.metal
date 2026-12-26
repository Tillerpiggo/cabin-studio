// Light, Motion, Tunnel and Texture. FXEngine puts the shared helpers from the
// top of FX.metal (samplers, hash, noise, turn, hue, shards, ground) in front
// of this file, so both libraries agree on what a layer is.
//
// A layer has no depth, so these effects read its brightness as height. Bright
// lines become ridges, soft shapes become domes, and light can fall on them.
// `mass` is how much of the layer is there: light on black, ink on paper, or
// anything solid.
//
// u[0] size, beat, mix, clones    u[1] the first four knobs
// u[2] lane color                 u[4...15] one action each: level, open, shut, age
constant float PI2=6.2831853;

struct Ground {float3 base;float paper;};
static float body(float4 c,Ground g) {return g.paper>0.5 ? saturate(1.6*peak(abs(c.rgb-g.base))):peak(c.rgb);}
static float relief(texture2d<float> dry,texture2d<float> near,texture2d<float> wide,float2 q,Ground g) {
    return 0.22*body(dry.sample(soft,uv(q)),g)+0.78*body(near.sample(soft,uv(q)),g)+0.55*body(wide.sample(soft,uv(q)),g);
}
static float3 slope(texture2d<float> dry,texture2d<float> near,texture2d<float> wide,float2 p,float e,Ground g) {
    float x=relief(dry,near,wide,p+float2(e,0),g)-relief(dry,near,wide,p-float2(e,0),g);
    float y=relief(dry,near,wide,p+float2(0,e),g)-relief(dry,near,wide,p-float2(0,e),g);
    return float3(x,y,0)/(2*e);
}
static float3 spectrum(float x) {return 0.5+0.5*cos(PI2*(x+float3(0,0.67,0.33)));}
// Too much light runs to white instead of clipping one channel at a time.
static float3 bright(float3 c) {float over=max(0.0,peak(c)-1);return saturate(c+over*0.45);}
// A studio in every direction: two soft boxes, a horizon and a dark floor.
static float3 studio(float3 r) {
    float up=r.y*-1;
    float sky=smoothstep(-0.05,0.9,up)*0.55,floor_light=smoothstep(0.1,-0.7,up)*0.10;
    float box=smoothstep(0.30,0.42,r.x)*smoothstep(0.86,0.74,r.x)*smoothstep(-0.55,-0.40,up)*smoothstep(0.75,0.6,up);
    float strip=smoothstep(0.09,0.02,abs(r.x+0.62))*smoothstep(-0.8,-0.5,up);
    float line=exp(-pow(up*14,2.0))*0.55;
    return sky*float3(0.72,0.84,1.0)+floor_light*float3(1.0,0.7,0.5)+box*1.5+strip*1.2+line;
}

kernel void light(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                  texture2d<float> near [[texture(2)]],texture2d<float> wide [[texture(3)]],
                  constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float n=u[0].x,t=u[0].y,depth=u[1].x,gloss=u[1].y,speed=u[1].z,color=u[1].w,g;
    float2 p=(float2(tid)+0.5)/n*2-1;
    float4 now=dry.sample(soft,uv(p));
    Ground bed={now.a>0.5 ? ground(dry):float3(0),now.a};
    float e=2.2/n+0.0022;
    float3 grad=slope(dry,near,wide,p,e,bed);
    float h=relief(dry,near,wide,p,bed),mass=max(solid(now),smoothstep(0.03,0.30,body(now,bed)+0.35*body(near.sample(soft,uv(p)),bed)));
    float3 N=normalize(float3(-grad.xy*0.085*depth,1)),V=float3(0,0,1),c=now.rgb,add=0;
    float3 lamp=mix(float3(1),saturate(u[2].rgb*1.25),min(1.0,0.35+0.4*color)),cool=hue(lamp,0.42);
    // On paper, shade by multiplying: ink must stay ink.
    float dark=now.a>0.5 ? 0.72:0.30;
    // Highlights add to the picture, so a picture that fills the frame gets less.
    float full=0;
    for(int k=0;k<9;k++) full+=body(wide.sample(soft,uv(float2(k%3-1,k/3-1)*0.62)),bed)/9;
    float room=1/(0.62+1.5*full);
    if((g=u[4].x)>0.002) {
        // Relief: one key light walks around the picture, one cool light answers.
        float a=t*0.35*speed-0.9;
        float3 L=normalize(float3(cos(a),sin(a),0.62)),M=normalize(float3(-cos(a),-sin(a),0.35));
        float key=max(0.0,dot(N,L))*1.25,fill=max(0.0,dot(N,M));
        float spec=pow(max(0.0,dot(N,normalize(L+V))),46.0),back=pow(max(0.0,dot(N,normalize(M+V))),20.0);
        float3 lit=c*(dark+1.05*key)+c*cool*fill*0.5*color+(lamp*spec*0.75+cool*back*0.22*color)*gloss*mass;
        c=mix(c,lit,min(1.0,g));
    }
    if((g=u[5].x)>0.002) {
        // Chrome: the surface shows a studio that turns slowly around it.
        float3 R=reflect(-V,normalize(float3(N.xy*1.5,N.z)));
        R.xz=turn(R.xz,0.45*sin(t*0.4*speed));
        float3 metal=studio(R),own=normalize(c+0.04)*1.5;
        metal*=mix(float3(1.12,1.08,1.05),own,min(0.92,0.40+0.45*color));
        c=mix(c,metal*(0.35+0.8*h)*(0.6+0.4*gloss)+0.12*c,min(1.0,g)*mass);
    }
    if((g=u[6].x)>0.002) {
        // Foil: a film a few wavelengths thick. Its color follows the angle.
        float face=N.z,film=(1.6+1.5*color)*(1-face)*2.2+0.55*h+0.16*dot(p,float2(0.8,0.6))-t*0.11*speed;
        float3 sheen=spectrum(film),wet=0.35*c+sheen*(0.20+0.75*luma(now.rgb)+0.45*pow(1-face,1.2));
        wet+=pow(max(0.0,dot(N,normalize(float3(0.5,-0.6,0.8)))),60.0)*0.8*gloss;
        c=mix(c,wet,min(1.0,g)*mass*0.92);
    }
    if((g=u[7].x)>0.002) {
        // Rim: the front goes dark and two colors catch the edges.
        float edge=min(1.3,pow(saturate(1-N.z),0.62)*2.1),side=dot(normalize(N.xy+1e-5),float2(cos(t*0.5*speed),sin(t*0.5*speed)));
        float3 rim=lamp*smoothstep(-0.1,0.9,side)+cool*smoothstep(-0.1,0.9,-side);
        float3 lit=c*(now.a>0.5 ? 0.75:0.36)+rim*edge*mass*(0.45+0.65*gloss);
        c=mix(c,lit,min(1.0,g));
    }
    if((g=u[8].x)>0.002) {
        // Orbit: three colored bulbs fly close over the surface.
        float3 sum=0,bulbs=0;
        for(int k=0;k<3;k++) {
            float a=t*(0.62+0.17*k)*speed+k*2.0944;
            float2 at=float2(cos(a),sin(a*(1.0+0.5*k)+k))*(0.52+0.13*k);
            float3 d=float3(at-p,0.26-0.12*h),glow=k==0 ? lamp:hue(saturate(u[2].rgb*1.4+0.08),(k==1 ? 0.33:-0.33)*min(1.4,0.35+color));
            float near2=dot(d,d),fall=1/(0.35+7*near2);
            float3 L=normalize(d);
            float shine=pow(max(0.0,dot(N,normalize(L+V))),38.0);
            sum+=glow*(max(0.0,dot(N,L))*fall*2.1*(0.25+luma(c)+0.35*c)+shine*fall*1.3*gloss*(0.15+mass));
            bulbs+=glow*exp(-dot(d.xy,d.xy)*1500)*1.4+glow*exp(-dot(d.xy,d.xy)*60)*0.10;
        }
        c=mix(c,now.a>0.5 ? c*(0.55+sum*1.1):c*0.20+sum*(0.12+mass)*0.62*room+bulbs,min(1.0,g));
    }
    if((g=u[9].x)>0.002) {
        // Sweep: a sheet of light crosses on the note, then once every two beats.
        float x=dot(p,normalize(float2(0.86,0.5)))+0.30*h*depth,at=-1.7+3.4*fract(u[9].w*0.5*max(0.1,speed));
        float sheet=exp(-pow((x-at)*7.5,2.0)),thin=exp(-pow((x-at-0.24)*30,2.0))*0.6,trail=exp(-max(0.0,at-x)*2.6)*step(x,at)*0.30;
        float s=sheet+thin+trail;
        // The light fills what is left below white, so bright surfaces keep their shape.
        float3 lit=saturate(c*(0.62+0.4*depth*0.4)),gain=s*(c*1.3+lamp*mass*0.40*gloss);
        c=mix(c,1-(1-lit)*exp(-gain),min(1.0,g));
    }
    if((g=u[10].x)>0.002) {
        // Caustics: light through moving water, bent again by the surface.
        float2 q=p*3.1+N.xy*0.9*depth;float web=1;
        float2 w=q;float time=t*0.55*speed+3;
        for(int k=0;k<4;k++) {
            float s=time*(1-3.5/(k+4.0));
            w=q+float2(cos(s-w.x)+sin(s+w.y),sin(s-w.y)+cos(s+w.x));
            web+=1/length(float2(q.x/(sin(w.x+s)/0.0125),q.y/(cos(w.y+s)/0.0125))+1e-4);
        }
        float ray=pow(saturate(1.17-pow(web/4,1.4)),8.0);
        float3 water=mix(float3(1),mix(cool,lamp,ray),min(1.0,0.4+0.4*color));
        c=mix(c,c*(0.52+3.0*ray*water)+water*ray*mass*0.42*gloss*room,min(1.0,g));
    }
    if((g=u[11].x)>0.002) {
        // Backlit: a wall behind the layer catches its glow and its shadow.
        float2 off=0.055*(0.4+depth)*float2(cos(t*0.3*speed+0.8),sin(t*0.3*speed+0.8));
        float cast=smoothstep(0.05,0.55,body(near.sample(soft,uv(p-off)),bed)+0.3*body(wide.sample(soft,uv(p-off*1.4)),bed));
        float3 wall=wide.sample(soft,uv(p*0.94)).rgb*1.25+lamp*0.12*(0.35+color)*exp(-1.5*dot(p,p));
        if(now.a>0.5) c=mix(c,c*(1-0.42*cast*(1-mass)),min(1.0,g));
        else c=mix(c,c*(0.86+0.14*mass)+wall*(1-0.92*cast)*(1-mass),min(1.0,g));
    }
    if((g=u[12].x)>0.002) {
        // Haze: what is dim is far away, and air lies in front of it.
        float2 drift=float2(t*0.07,-t*0.04)*speed;
        float air=0.35+0.95*cloud(p*1.5+drift)*(0.7+0.5*cloud(p*3.4-drift*1.7)),far=1-smoothstep(0.10,0.85,h);
        float3 mist=(wide.sample(soft,uv(p)).rgb*1.5+lamp*0.13*(0.4+color))*air;
        c=mix(c,now.a>0.5 ? mix(c,bed.base,0.55*far*air):c*(1-0.45*far)+mist*(0.30+0.75*far)*min(1.4,0.4+0.6*depth),min(1.0,g));
    }
    if((g=u[13].x)>0.002) {
        // Streak: a cheap wide lens. Bright spots smear sideways, a little blue.
        float3 s=0;float sum_w=0;
        for(int k=-14;k<=14;k++) {
            float x=k*0.052*(0.4+0.6*depth),w=exp(-abs(k)*0.17);
            float3 q=abs(near.sample(soft,uv(p+float2(x,0))).rgb-bed.base*bed.paper);
            s+=q*smoothstep(0.45,1.0,peak(q))*w;sum_w+=w;
        }
        s*=3.6/sum_w*(0.86+0.14*sin(t*7*speed+p.y*3));
        s*=mix(float3(1),float3(0.45,0.75,1.5),min(1.0,0.3+0.5*color));
        // The streak fills what the picture leaves dark and never buries it.
        s/=1+0.9*s;
        c=mix(c,now.a>0.5 ? c-s*0.5:c*(0.94-0.25*full)+s*(0.35+0.45*gloss)*room*(1-0.85*saturate(c)),min(1.0,g));
    }
    if((g=u[14].x)>0.002) {
        // Current: pulses run along the shapes, the way light runs in a trace.
        float a=atan2(p.y,p.x)/PI2,flow=a*3+length(p)*1.7+h*0.55*depth-t*0.75*speed;
        float run=fract(flow),pulse=exp(-run*7.5)+exp(-(1-run)*46.0);
        float3 lit=hue(c,(run-0.2)*0.20*color);
        c=mix(c,now.a>0.5 ? mix(c,bed.base,0.55*(1-pulse)):lit*(0.24+2.3*pulse)+lamp*pulse*mass*0.24*gloss*room,min(1.0,g));
    }
    if((g=u[15].x)>0.002) {
        // Glint: four-pointed stars where the picture is brightest.
        float cells=9;float3 stars=0;
        float2 cell=floor(uv(p)*cells);
        for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
            float2 id=cell+float2(x,y);
            float tick=floor(t*2*max(0.1,speed)+hash(id)*4),life=fract(t*2*max(0.1,speed)+hash(id)*4);
            float2 at=((id+0.15+0.7*float2(hash(id+tick*3.1),hash(id+tick*5.7+9)))/cells)*2-1;
            float3 q=near.sample(soft,uv(at)).rgb;
            float power=smoothstep(0.30,0.85,peak(abs(q-bed.base*bed.paper)))*step(0.42,hash(id+tick*7.3+2))*sin(3.1415927*life);
            float2 d=abs(p-at);
            float star=exp(-d.x*13-d.y*190)+exp(-d.y*13-d.x*190)+0.8*exp(-dot(d,d)*2600);
            stars+=star*power*mix(float3(1),normalize(q+0.05)*1.6,min(1.0,0.25+0.4*color));
        }
        add+=stars*g*(0.8+0.8*gloss)*1.2;
    }
    c=bright(max(0.0,c)+add*(now.a>0.5 ? 0.6:1.0));
    out.write(float4(mix(now.rgb,c,min(1.0,u[0].z)),now.a),tid);
}

// Many copies of the layer in formation. The processor sends each copy as the
// inverse of its perspective, back to front, so near copies cover far ones.
struct Clone {float4 x,y,w,look;}; // look: turn of hue, brightness, picture, solidity
kernel void motion(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                   array<texture2d<float>,6> past [[texture(2)]],constant float4 *u [[buffer(0)]],constant Clone *clones [[buffer(1)]],
                   uint2 tid [[thread_position_in_grid]]) {
    float2 p=(float2(tid)+0.5)/u[0].x*2-1;
    float4 now=dry.sample(soft,uv(p));
    float3 base=now.a>0.5 ? ground(dry):float3(0),c=base;
    float formed=u[3].x,held=0;
    int count=int(u[0].w);
    for(int k=0;k<count;k++) {
        constant Clone &m=clones[k];
        float w=m.w.x*p.x+m.w.y*p.y+m.w.z;
        if(abs(w)<1e-5) continue;
        float2 q=float2(m.x.x*p.x+m.x.y*p.y+m.x.z,m.y.x*p.x+m.y.y*p.y+m.y.z)/w;
        float r=dot(q,q);
        if(r>1.21) continue;
        float fade=mix(1.0,smoothstep(1.05,0.93,sqrt(r)),formed);
        float4 shot=past[int(m.look.z)].sample(soft,uv(q));
        float3 s=shot.rgb;float thing=solid(shot);
        if(now.a>0.5) {c+=(s-base)*fade*(m.look.y*0.8+0.2);continue;}
        // Dim air thins out well before the rim, or each copy would sit on a disc.
        fade*=mix(1.0,mix(smoothstep(0.95,0.40,sqrt(r)),1.0,max(thing,smoothstep(0.28,0.70,peak(s)))),formed);
        s=mix(s,hue(s,m.look.x),step(0.002,abs(m.look.x)))*m.look.y*fade;
        // Solid where the copy is bright, clear where it is dark.
        float cover=smoothstep(0.03,0.42,peak(s))*m.look.w*fade;
        thing*=fade;held+=(1-held)*thing;
        c=mix(mix(max(c,s),s,cover),s+c*(1-thing),smoothstep(0.0,0.1,thing));
    }
    float4 all=mix(now,float4(saturate(c),now.a>0 ? now.a:-held),smoothstep(0.0,0.10,formed));
    out.write(mix(now,all,min(1.0,u[0].z)),tid);
}

// Endless rooms. Each action says where on the layer a screen point looks.
struct Look {float2 q;float shade,glow,foot;};
static float tri(float x) {return abs(fract(x*0.5)*2-1)*2-1;}
static float2 cdiv(float2 a,float2 b) {return float2(dot(a,b),a.y*b.x-a.x*b.y)/max(1e-6,dot(b,b));}
// Beats land: a value that moves early in each beat and rests on the next one.
static float strut(float x) {float f=fract(x),k=saturate(f/0.55),o=k-1;return floor(x)+1+2.4*o*o*o+1.4*o*o;}
static Look dive(int j,float2 p,constant float4 *u,float n) {
    float t=u[0].y,deep=0.35+0.65*u[1].x,rep=u[1].y,speed=u[1].z,twist=u[1].w,age=u[4+j].w;
    // The room rushes past as the note lands.
    t=t*speed+0.55*(1-exp(-age*2.2));
    float r=max(1e-4,length(p)),a=atan2(p.y,p.x);
    Look v={p,1,0,1};
    switch(j) {
    case 1: {
        // Tube: the picture is wallpaper in a pipe that bends.
        float2 o=p-0.22*twist*float2(sin(t*0.6),cos(t*0.47))*saturate(1.1-r);
        r=max(1e-4,length(o));a=atan2(o.y,o.x);
        float z=0.62*deep/r+t*0.8,turns=max(1.0,round(1+rep));
        v.q=0.97*float2(tri(a/PI2*2*turns+0.12*twist*z),tri(z));
        v.shade=smoothstep(0.02,0.50,r)*(0.82+0.18*cos(a*2+z));v.foot=0.62*deep/(r*r)*2;v.glow=0.05/r;break;
    }
    case 2: {
        float2 q=abs(p);
        r=max(1e-4,max(q.x,q.y));
        float side=q.x>q.y ? p.y/q.x:p.x/q.y,wall=q.x>q.y ? (p.x>0 ? 0.78:0.62):(p.y<0 ? 1.0:0.46);
        float z=0.55*deep/r+t*0.7;
        v.q=0.97*float2(tri(side*max(1.0,round(rep))+1+0.35*twist*sin(z*0.7)),tri(z));
        v.shade=wall*smoothstep(0.02,0.42,r);v.foot=1.9*deep/(r*r);
        v.glow=0.55*exp(-abs(abs(side)-1)*r*90)+0.25*exp(-abs(fract(z*0.5+0.5)-0.5)*r*70);break;
    }
    case 3: {
        // Hexagon: frames in a row, each one turned a little further.
        float z0=log(r)/0.66,ring;
        float2 q=p;
        for(int k=0;k<2;k++) {
            float2 h=turn(p,0.16*twist*strut(t*0.5)+0.10*twist*z0);
            float s=PI2/6,b=atan2(h.y,h.x);b=b-s*floor(b/s+0.5);
            q=length(h)*float2(cos(b),sin(b));z0=log(max(1e-4,q.x))/0.66;
        }
        ring=z0*max(0.5,rep)-t*0.9;
        float f=fract(ring),along=q.y/max(1e-4,q.x)/0.5774;
        v.q=float2(along*0.95,(f*2-1)*0.95)*float2(1,fmod(abs(floor(ring)),2)>0.5 ? 1:-1);
        v.shade=smoothstep(0.03,0.30,r)*(0.55+0.45*f);v.foot=2.6/r;
        v.glow=0.9*smoothstep(0.10,0.0,min(f,1-f))*smoothstep(0.03,0.3,r);break;
    }
    case 4: {
        // Torus: walk a ray through a ring that rolls in on itself.
        float3 o=float3(0,0,-3.15+0.75*deep),d=normalize(float3(p*0.92,1.35));
        float tilt=0.75+0.25*twist*sin(t*0.4);
        o.yz=turn(o.yz,tilt);d.yz=turn(d.yz,tilt);o.xz=turn(o.xz,t*0.25);d.xz=turn(d.xz,t*0.25);
        float z=0,hit=0;float3 x=o;
        for(int k=0;k<56;k++) {
            x=o+d*z;
            float s=length(float2(length(x.xz)-0.98,x.y))-0.46;
            if(s<0.0015) {hit=1;break;}
            z+=s;if(z>6) break;
        }
        if(hit<0.5) {v.q=p*0.55;v.shade=0.16;return v;}
        float around=atan2(x.z,x.x)/PI2,tube=atan2(x.y,length(x.xz)-0.98)/PI2,rings=max(1.0,round(1+2*rep));
        float3 mid=normalize(float3(x.x,0,x.z))*0.98,N=normalize(x-mid);
        v.q=0.97*float2(tri(around*2*rings+twist*tube*2),tri(tube*4+t*0.55));
        float facing=max(0.0,-dot(N,d));
        v.shade=0.22+0.95*facing;v.glow=0.55*pow(1-facing,3.0);v.foot=(1+z)*1.8/max(0.25,facing);break;
    }
    case 5: {
        // Portal: everything pours out of one hole and into another.
        float2 h=0.50*float2(cos(0.25*t),sin(0.25*t));
        float2 w=cdiv(p-h,p+h);
        float lr=log(max(1e-5,length(w))),b=atan2(w.y,w.x)/PI2,arms=max(1.0,round(1+rep));
        v.q=0.97*float2(tri(b*2*arms+0.22*twist*lr),tri(lr*0.62/deep+t*0.7));
        float pole=min(length(p-h),length(p+h));
        v.shade=smoothstep(0.0,0.20,pole)*(0.75+0.25*cos(lr));v.glow=0.022/max(0.02,pole);v.foot=0.8/max(0.02,pole);break;
    }
    case 6: {
        // Mirrors: a box with the picture on every wall and mirrors behind it.
        float3 o=float3(0.25*sin(t*0.31),0.2*cos(t*0.27),-0.35),d=normalize(float3(p,0.85+0.3*deep));
        d.xz=turn(d.xz,0.35*twist*sin(t*0.23)+t*0.12);d.xy=turn(d.xy,0.2*twist*sin(t*0.19));
        v.shade=0;v.glow=0;
        float3 near_side=(sign(d)-o)/d;
        // Walk to a wall whose depth depends on Repeat: deeper is one more bounce.
        float travel=0;int bounce=int(1+2*rep);
        float3 x=o,axis=0;
        for(int k=0;k<=bounce;k++) {
            near_side=(sign(d)-x)/d;
            float s=min(near_side.x,min(near_side.y,near_side.z));
            axis=step(near_side,float3(s+1e-5));x+=d*s;travel+=s;
            float3 q=abs(x)*(1-axis);
            float edge=max(q.x,max(q.y,q.z));
            float2 face=axis.x>0.5 ? x.zy:axis.y>0.5 ? x.xz:x.xy;
            float frame=smoothstep(0.93,0.985,edge);
            v.glow+=frame*exp(-0.35*travel)*0.75;
            // The picture hangs in the middle. Around it the wall is a mirror.
            if(k==bounce || max(abs(face.x),abs(face.y))<0.62 || frame>0.5) {v.q=face/(k==bounce ? 1.0:0.62);v.shade=exp(-0.13*travel)*(1-frame);break;}
            d=mix(d,-d,axis);
        }
        v.foot=1.6*travel;break;
    }
    case 7: {
        // Snowflake: fold, shift, enlarge, five times over.
        float s=PI2/6,scale=1.32+0.22*deep,size=1,trap=9;
        float2 q=turn(p,0.10*t)*(1.15-0.12*sin(t*0.5));
        for(int k=0;k<4;k++) {
            float b=atan2(q.y,q.x);b=abs(b-s*floor(b/s+0.5));
            q=length(q)*float2(cos(b),sin(b));
            q=q*scale-float2(0.42+0.16*rep,0.10*twist*(0.6+0.4*sin(t*0.37+k)))*(1.0-0.08*k);
            q=turn(q,0.12*twist*sin(t*0.29));
            size*=scale;trap=min(trap,abs(q.y));
        }
        v.q=turn(q,0.13*t)*0.85;v.shade=0.45+0.55*smoothstep(0.0,0.22,trap);v.glow=0.55*exp(-trap*34);v.foot=size*0.85;break;
    }
    case 8: {
        // Carpet: the picture, eight more around it, and eight around each.
        float zoom=exp2(-1.584963*fract(t*0.25));
        float2 q=(turn(p,0.5*twist*sin(t*0.13)*0.6)*zoom)*0.5+0.5;
        float size=zoom;v.shade=0;v.q=0;
        // Zooming in on a corner of the middle keeps the pattern endless.
        q=fract(q*1.0);
        for(int k=0;k<5;k++) {
            float2 g=floor(q*3),f=fract(q*3);size*=3;
            if(g.x==1 && g.y==1) {
                float2 m=f*2-1;v.q=m*1.02;
                float rim=max(abs(m.x),abs(m.y));
                v.shade=(1-0.10*k)*smoothstep(1.0,0.93,rim);v.glow=0.5*smoothstep(0.90,0.97,rim)*(1-0.15*k);break;
            }
            q=f;
        }
        v.foot=size;break;
    }
    case 9: {
        // Bubbles: circles packed between circles. Each one is a lens that
        // holds the whole picture, and the gaps hold smaller ones.
        float cells=0.75+0.55*rep,size=cells,found=0;
        float2 q=p*cells+0.35*float2(sin(t*0.23),cos(t*0.19));
        v.shade=0.05;v.q=0;
        for(int k=0;k<4 && found<0.5;k++) {
            float2 id=floor(q),f=(q-id)*2-1;size*=2;
            float swell=0.90+0.06*sin(t*1.7+hash(id+k*7.0)*6.28),l=length(f)/swell;
            if(l<1) {
                float z=sqrt(1-l*l);
                // A glass ball turns the picture over and bends its edge.
                v.q=turn(f/swell*(0.45+0.55*deep)/(0.35+0.65*z),0.5*twist*sin(t*0.4+hash(id)*6.28));
                v.shade=0.35+0.75*z;v.glow=0.75*pow(1-z,3.5)+1.2*exp(-dot(f-float2(-0.36,-0.42),f-float2(-0.36,-0.42))*60);
                v.foot=size/max(0.25,z);found=1;
            }
            // The gaps sit on the corners: a finer sheet, shifted half a cell.
            q=(q+0.5)*(k==0 ? 1.0:2.0);if(k==0) {q=(q-floor(q)-0.5)*2.42+0.5+floor(q)*4;size*=1.21;}
        }
        break;
    }
    case 10: {
        // Disk: tiles of one size on a curved plane, crowding to the rim.
        float R=0.97;float2 q=p/R;float rr=dot(q,q);
        if(rr>=0.998) {v.shade=0;v.glow=0.5*exp(-(sqrt(rr)-1)*26);v.q=0;return v;}
        float2 move=0.42*float2(cos(t*0.29),sin(t*0.29));
        // Slide the plane without bending it.
        float2 num=q+move,den=float2(1+dot(move,q),move.x*q.y-move.y*q.x);
        q=cdiv(num,den);
        float sides=5+round(clamp(rep,0.0,2.0)),s=PI2/sides;
        float ca=cos(3.14159265/sides),cb=0.70710678;
        // Circle that carries the edge of a tile with right-angled corners.
        float dc=ca/sqrt(max(1e-4,ca*ca+cb*cb-1)),rc=sqrt(dc*dc-1);
        float size=1,flips=0;
        for(int k=0;k<22;k++) {
            float b=atan2(q.y,q.x);float m=b-s*floor(b/s+0.5);
            q=length(q)*float2(cos(abs(m)),sin(abs(m)));
            float2 d=q-float2(dc,0);float l=dot(d,d);
            if(l>=rc*rc) break;
            float k2=rc*rc/l;q=float2(dc,0)+d*k2;size*=k2;flips+=1;
        }
        float seam=min(abs(length(q-float2(dc,0))-rc),q.y);
        v.q=turn(q,0.785*twist)*1.45;v.foot=min(60.0,size*1.45/(1-rr)*0.6);
        v.shade=(0.75+0.25*cos(flips*3.14159))*smoothstep(1.0,0.90,sqrt(rr));v.glow=0.6*exp(-seam*70);break;
    }
    case 11: {
        // Vortex: rings of the picture step round one after another.
        float w=0.30/max(0.35,rep),k=floor(log(r)/w),f=fract(log(r)/w);
        float way=fmod(abs(k),2)>0.5 ? 1:-1;
        float turnby=strut(t*0.5-k*0.09)*0.7854*way*twist+0.35*deep*log(r);
        v.q=turn(p,turnby);v.shade=0.62+0.38*sin(3.14159*f);v.glow=0.22*exp(-min(f,1-f)*30);v.foot=1.4;break;
    }
    }
    return v;
}
kernel void tunnel(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                   texture2d<float> near [[texture(2)]],texture2d<float> wide [[texture(3)]],
                   constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float n=u[0].x;
    float2 p=(float2(tid)+0.5)/n*2-1;
    float4 now=dry.sample(soft,uv(p));
    float3 base=now.a>0.5 ? ground(dry):float3(0),tint=mix(u[2].rgb,float3(1),0.25);
    float4 c=now;
    const float2 grid[4]={float2(-0.375,-0.125),float2(0.125,-0.375),float2(0.375,0.125),float2(-0.125,0.375)};
    for(int j=0;j<12;j++) {
        float g=u[4+j].x;
        if(g<=0.002) continue;
        float4 sum=0;
        for(int k=0;k<4;k++) {
            float2 q=p+grid[k]*2/n;
            float4 s;float shade=1,glow=0;
            if(j==0) {
                // Droste: the picture holds itself, one turn further in. Two
                // neighbours cross-fade, so the frame between them never shows.
                float span=log(2.2+2.2*u[1].x),r=max(1e-4,length(q)),a=atan2(q.y,q.x),spin=u[0].y*u[1].z+0.55*(1-exp(-u[4].w*2.2));
                float arms=round(u[1].w),x=log(r)/span+arms*a/PI2-spin*0.42,f=fract(x);
                float turned=a+0.14*spin,out_r=exp((f-1)*span)*1.35;
                float2 dir=float2(cos(turned),sin(turned)),inner=dir*out_r,outer=dir*out_r*exp(span);
                float far=2.0*max(1.0,out_r/r);
                float4 first=mix(dry.sample(folded,uv(inner)),near.sample(folded,uv(inner)),smoothstep(2.5,9.0,far));
                float4 next=dry.sample(folded,uv(outer*0.7));
                s=mix(first,next,smoothstep(0.32,0.0,f));
                shade=smoothstep(0.0,0.10,r);glow=0;
            }else{
                Look v=dive(j,q,u,n);
                float4 fine=dry.sample(folded,uv(v.q)),blurred=near.sample(folded,uv(v.q));
                s=mix(fine,blurred,smoothstep(3.0,11.0,v.foot));
                shade=v.shade;glow=min(1.3,v.glow);
            }
            sum.rgb+=base+(s.rgb-base)*saturate(shade)+(now.a>0.5 ? -0.35:0.55)*glow*tint*min(1.0,0.15+0.4*peak(wide.sample(soft,uv(q*0.5)).rgb)*3);
            // Walls stay solid in the dark, and where there is no wall there is nothing.
            sum.a+=s.a>0 ? s.a:s.a*smoothstep(0.0,0.03,shade);
        }
        sum/=4;
        // Opens like an iris from the middle.
        float r=length(p),gate=saturate(smoothstep(0.0,0.22,u[4+j].y*1.75-r)*(1-u[4+j].z));
        c=mix(c,sum,gate*min(1.0,g*1.5));
        c.rgb+=(now.a>0.5 ? -0.25:0.55)*tint*exp(-pow((u[4+j].y*1.75-r-0.1)*18,2.0))*step(u[4+j].y,0.99)*0.6;
    }
    c.rgb=saturate(c.rgb);
    out.write(mix(now,c,min(1.0,u[0].z)),tid);
}

// Position on a Hilbert curve of 2^order cells, and back.
static int hilbertIndex(int2 q,int order) {
    int d=0;
    for(int s=(1<<order)/2;s>0;s/=2) {
        int rx=(q.x&s)>0,ry=(q.y&s)>0;d+=s*s*((3*rx)^ry);
        if(ry==0) {if(rx==1) q=(1<<order)-1-q;q=q.yx;}
    }
    return d;
}
static int2 hilbertCell(int d,int order) {
    int2 q=0;
    for(int s=1;s<(1<<order);s*=2) {
        int rx=1&(d/2),ry=1&(d^rx);
        if(ry==0) {if(rx==1) q=s-1-q;q=q.yx;}
        q+=s*int2(rx,ry);d/=4;
    }
    return q;
}
static float segment(float2 p,float2 a,float2 b) {float2 d=b-a;return length(p-a-d*saturate(dot(p-a,d)/max(1e-6,dot(d,d))));}

kernel void surface(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],
                    texture2d<float> near [[texture(2)]],texture2d<float> wide [[texture(3)]],
                    constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float n=u[0].x,t=u[0].y,depth=u[1].x,scale=max(0.2,u[1].y),flow=u[1].z,color=u[1].w,g;
    float2 p=(float2(tid)+0.5)/n*2-1;
    float4 now=dry.sample(soft,uv(p));
    Ground bed={now.a>0.5 ? ground(dry):float3(0),now.a};
    float h=relief(dry,near,wide,p,bed),mass=max(solid(now),smoothstep(0.02,0.24,body(now,bed)+0.55*body(near.sample(soft,uv(p)),bed)));
    float3 grad=slope(dry,near,wide,p,2.2/n+0.003,bed),N=normalize(float3(-grad.xy*0.06*depth,1));
    // The pattern climbs over the shapes, so flat lines show their volume.
    float2 s=p+float2(0.10,0.17)*depth*(h-0.3)+N.xy*0.05*depth;
    float3 c=now.rgb,ownhue=normalize(c+0.03)*1.55;
    float px=2/n,a=now.a;
    // Lay lines over the layer: dark gaps, lit lines, a rainbow by Color.
    #define ETCH(ink,run) {float k=saturate(ink);float3 neon=mix(ownhue,spectrum(run)*1.25,min(1.0,0.55*color));\
        float3 lit=bed.paper>0.5 ? mix(c,mix(bed.base,c,0.25),1-k):c*(0.16+0.95*k)+neon*k*mass*(0.30+0.32*luma(now.rgb));\
        c=mix(c,lit,min(1.0,g)*(bed.paper>0.5 ? mass:1.0));}
    if((g=u[4].x)>0.002) {
        // Hilbert: one line visits every cell. Color travels along it.
        int order=clamp(int(round(3.6+scale)),3,6);float cells=float(1<<order);
        float2 q=(s*0.5+0.5);q=abs(fract(q*0.5)*2-1);q=clamp(q,0.0005,0.9995)*cells;
        int2 cell=int2(floor(q));int d=hilbertIndex(cell,order),last=(1<<(2*order))-1;
        float2 f=q-float2(cell)-0.5;float dist=9;
        if(d>0) dist=min(dist,segment(f,0,float2(hilbertCell(d-1,order)-cell)*0.5));
        if(d<last) dist=min(dist,segment(f,0,float2(hilbertCell(d+1,order)-cell)*0.5));
        float w=0.24,aa=px*cells*0.5;
        float line=smoothstep(w+aa,w-aa,dist),core=smoothstep(w,0.0,dist);
        float run=float(d)/float(last)*5-t*0.22*flow,wave=0.55+0.45*pow(0.5+0.5*cos(PI2*(float(d)*0.012-t*0.5*flow)),3.0);
        ETCH(line*(0.45+0.55*core)*wave,run)
    }
    if((g=u[5].x)>0.002) {
        // Circuit: traces, pads and packets. Neighbours agree on their edges.
        float cells=13*scale;float2 q=s*cells,cell=floor(q),f=fract(q)-0.5;
        float dist=9,links=0,packet=0;
        const float2 way[4]={float2(1,0),float2(-1,0),float2(0,1),float2(0,-1)};
        for(int k=0;k<4;k++) {
            float2 e=cell*2+way[k];
            if(hash(e*0.37+11)<0.46) continue;
            links+=1;
            float l=segment(f,0,way[k]*0.5);dist=min(dist,l);
            // A packet crosses the whole edge, from one pad to the next.
            float along=dot(f,way[k]),dir=k%2==0 ? 1:-1,at=fract(t*0.9*flow+hash(e+3)*7);
            float place=dir>0 ? along:1-along;
            packet=max(packet,smoothstep(0.11,0.0,abs(place-at))*step(l,0.09)*step(0.55,hash(e+floor(t*0.9*flow+hash(e+3)*7)*0.7)));
        }
        float aa=px*cells*0.7,line=links>0 ? smoothstep(0.055+aa,0.055-aa,dist):0;
        float r=length(f),pad=links==1 || links==4 ? smoothstep(0.17+aa,0.17-aa,r)*smoothstep(0.07-aa,0.07+aa,r):0;
        float chip=links==0 ? smoothstep(0.30+aa,0.30-aa,max(abs(f.x),abs(f.y)))*0.4:0;
        ETCH(max(max(line,pad)*1.0,max(chip*1.3,packet*1.5)),hash(floor(cell/4))+0.1*t*flow)
        c*=1+0.55*min(1.0,g);
        c+=packet*mass*min(1.0,g)*(bed.paper>0.5 ? -0.4:0.8);
    }
    if((g=u[6].x)>0.002) {
        // Contour: lines of equal height, all the same width.
        float field=h*(5+7*depth)*scale+0.9*cloud(p*1.4+0.05*t*flow)*scale-t*0.45*flow;
        float rate=length(grad.xy)*(5+7*depth)*scale+1.2*scale;
        float away=abs(fract(field)-0.5)/max(rate,1e-3),line=smoothstep(px*2.4,px*0.5,away)+0.35*smoothstep(px*9,0.0,away);
        ETCH(line,floor(field)*0.11)
    }
    if((g=u[7].x)>0.002) {
        // Stripes: black and white op art that swells over the picture.
        float x=(s.y+0.32*depth*h+0.02*sin(p.x*5+t*flow))*13*scale-t*0.6*flow,f=abs(fract(x)-0.5)*2;
        float aa=px*13*scale*(1+3*length(grad.xy)*0.2),band=smoothstep(0.5-aa,0.5+aa,f);
        ETCH(band*(0.75+0.25*N.z),x*0.06)
    }
    if((g=u[8].x)>0.002) {
        // Dots: raised beads, large where the picture is bright.
        float cells=15*scale;float2 q=s*cells,b=float2(q.x+0.5*fmod(floor(q.y/0.866)+200,2),q.y/0.866),id=floor(b);
        float2 f=(fract(b)-0.5)*float2(1,0.866),at=p-f/cells;
        float4 from=near.sample(soft,uv(at));float3 tone=from.rgb;float size=clamp(0.13+0.42*body(from,bed),0.0,0.47);
        a=mix(a,from.a,min(1.0,g));
        float r=length(f),aa=px*cells*0.8,disc=smoothstep(size+aa,size-aa,r);
        float z=sqrt(saturate(1-r*r/(size*size))),shade=0.35+0.65*saturate(dot(normalize(float3(f/size,z+0.05)),normalize(float3(-0.5,-0.7,0.8))));
        float spec=pow(saturate(dot(normalize(float3(f/size,z+0.05)),normalize(float3(-0.35,-0.5,1)))),28.0);
        float3 bead=mix(tone*1.35,peak(tone)*spectrum(0.12*(id.x+id.y*0.5)-0.1*t*flow),min(1.0,0.45*color));
        c=mix(c,bed.paper>0.5 ? mix(bed.base,tone*(0.7+0.4*shade),disc):bead*shade*disc*1.15+spec*disc*mass*0.6,min(1.0,g));
    }
    if((g=u[9].x)>0.002) {
        // Scales: rows of overlapping plates, each with its own sheen.
        float cells=9*scale;float2 q=s*cells;q.y+=0;float3 best=0;float found=0;
        for(int k=1;k>=-1 && found<0.5;k--) {
            float row=floor(q.y*2)+k;float2 f=float2(fract(q.x+0.5*fmod(row+200,2))-0.5,q.y-row*0.5+0.0);
            float r=length(f*float2(1,0.92));
            if(r<0.62 && f.y>-0.05) {
                found=1;float2 id=float2(floor(q.x+0.5*fmod(row+200,2)),row);
                float lift=smoothstep(0.62,0.50,r),tilt=0.5+0.5*sin(t*0.8*flow+hash(id)*6+id.y*0.35);
                best=float3((0.35+0.65*r/0.62)*lift,hash(id)*0.25+id.y*0.05+0.35*tilt,smoothstep(0.62,0.585,r)*smoothstep(0.50,0.57,r));
            }
        }
        float3 plate=c*(0.25+0.95*best.x)+spectrum(best.y+0.3*length(p))*mass*(0.10+0.24*color)*best.x+best.z*mass*0.35;
        c=mix(c,bed.paper>0.5 ? mix(c,c*(0.5+0.6*best.x),mass):plate,min(1.0,g));
    }
    if((g=u[10].x)>0.002) {
        // Weave: threads go over and under.
        float2 q=turn(s,0.7853982)*17*scale,cell=floor(q),f=fract(q)-0.5;
        bool over=fmod(cell.x+cell.y+400,2)>0.5;float across=over ? f.x:f.y,along=over ? f.y:f.x;
        float round_=sqrt(saturate(1-pow(across/0.46,2.0))),dip=0.55+0.45*cos(along*3.1415927);
        float fibre=0.88+0.12*sin((along*9+across*22)*3.14);
        ETCH(round_*dip*fibre,(over ? cell.x:cell.y)*0.045-0.08*t*flow+(over ? 0:0.33))
    }
    if((g=u[11].x)>0.002) {
        // Cells: glowing walls between living cells, and smaller cells inside.
        float2 drift=0.18*flow*float2(sin(t*0.5),cos(t*0.41));
        float4 a=shards(s*3.4*scale+drift+5),b=shards(s*9.5*scale-drift*2+17);
        float wall=exp(-a.w*13)+0.45*exp(-b.w*15),ripple=0.5+0.5*cos(length(a.xy)*22-t*2.2*flow);
        ETCH(wall*1.15+0.20*ripple*smoothstep(0.1,0.4,a.w),a.z+0.35*length(a.xy)-0.1*t*flow)
    }
    if((g=u[12].x)>0.002) {
        // Hexes: columns pushed out as far as the picture is bright.
        float cells=9.5*scale;const float2 k=float2(1,1.7320508);
        float2 q=p*cells,a0=fmod(q+400*k,k)-k*0.5,b0=fmod(q+400*k+k*0.5,k)-k*0.5,f=dot(a0,a0)<dot(b0,b0) ? a0:b0,at=(q-f)/cells;
        float4 from=near.sample(soft,uv(at));float3 tone=from.rgb;float lift=body(from,bed);
        a=mix(a,from.a,min(1.0,g));
        lift*=0.8+0.2*sin(t*1.5*flow+dot(at,float2(3,5)));
        float2 fs=f-float2(0.13,0.21)*lift*depth;
        float2 e=abs(fs),e2=abs(f);float hex=max(dot(e,normalize(k)),e.x),foot=max(dot(e2,normalize(k)),e2.x);
        float aa=px*cells*0.8,top=smoothstep(0.42+aa,0.42-aa,hex),side=smoothstep(0.46+aa,0.46-aa,foot)*(1-top),rim=smoothstep(0.42+aa,0.42-aa,hex)*smoothstep(0.34,0.41,hex);
        float3 cap=mix(tone*1.9,peak(tone)*1.7*spectrum(lift*0.6+0.06*t*flow+0.1*length(at)),min(1.0,0.4*color));
        c=mix(c,bed.paper>0.5 ? mix(bed.base*0.9,tone,top)*(1-0.3*side):cap*(top*(0.72+0.7*rim)+side*0.26),min(1.0,g));
    }
    if((g=u[13].x)>0.002) {
        // Brushed: hair lines round the middle, and the highlight they make.
        float r=length(p),a=atan2(p.y,p.x);
        float hair=0.6*noise(float2(r*210*scale,a*2.2))+0.4*noise(float2(r*460*scale,a*5+7));
        float shine=pow(abs(cos(a-0.45*t*flow+0.9*h*depth+(hair-0.5)*0.5)),9.0)+0.6*pow(abs(cos(a*1.0+0.32*t*flow+1.3+(hair-0.5)*0.6)),22.0);
        float3 metal=c*(0.45+0.75*hair)+mix(float3(1),spectrum(a/PI2+r),min(1.0,0.45*color))*shine*(0.14+0.40*h)*mass;
        c=mix(c,bed.paper>0.5 ? c*(0.86+0.28*hair):metal,min(1.0,g));
    }
    if((g=u[14].x)>0.002) {
        // Grain: film stock. Heaviest in the midtones, with a little dust.
        float tick=floor(t*12*max(0.1,flow));float2 q=float2(tid)/max(1.0,n/(620*scale));
        float3 grain=float3(noise(q+tick*7.1),noise(q*1.03+tick*3.7+40),noise(q*0.97+tick*5.3+80))-0.5;
        grain=mix(float3(grain.g),grain,min(1.0,color));
        float l=luma(c),mid=0.30+2.8*l*(1-l);
        float2 dust_cell=floor(p*7),dust_at=fract(p*7)-float2(hash(dust_cell+tick*1.3),hash(dust_cell+tick*2.9+5));
        float dust=step(0.985,hash(dust_cell+tick*0.77))*smoothstep(0.05,0.01,length(dust_at*float2(1,0.6+hash(dust_cell))));
        float3 film=c*(1.02-0.12*dot(p,p))+grain*mid*0.50*(0.4+0.6*depth)+0.018+dust*0.35;
        c=mix(c,film,min(1.0,g));
    }
    if((g=u[15].x)>0.002) {
        // Smoke: the picture comes apart into curls that keep its colors.
        float2 up=float2(0.0,t*0.16*flow),q=p*2.0*scale;
        float2 w=float2(cloud(q+up),cloud(q+up+5.2))-0.5,w2=float2(cloud(q*1.7+w*3+up*1.6),cloud(q*1.7+w*3+up*1.6+8.1))-0.5;
        float2 at=p+(w*0.34+w2*0.22)*depth;
        float3 puff=near.sample(soft,uv(at)).rgb*0.75+wide.sample(soft,uv(at)).rgb*0.85;
        a=mix(a,near.sample(soft,uv(at)).a,min(1.0,g));
        float body_=0.30+1.35*smoothstep(0.30,0.72,cloud(q*1.3+w2*2.6+up));
        float3 fume=mix(puff,peak(puff)*spectrum(w2.x*1.2+0.05*t),min(0.8,0.3*color));
        c=mix(c,bed.paper>0.5 ? mix(c,near.sample(soft,uv(at)).rgb,0.8):fume*body_*0.62+now.rgb*0.10,min(1.0,g));
    }
    out.write(mix(now,float4(bright(max(0.0,c)),a),min(1.0,u[0].z)),tid);
}

// Moves the layer as a whole. A screen point goes back through where it stands,
// how large it is and which way it faces. Four rays a pixel keep edges smooth.
kernel void place(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float n=u[0].x;int edges=int(u[0].w);
    float2 at=float2(tid)+0.5;
    float4 now=dry.sample(soft,at/n);
    float4 base=float4(now.a>0.5 ? ground(dry):float3(0),max(0.0,now.a)),sum=0;
    for(int k=0;k<4;k++) {
        // Up is up here, and down in the picture's rows.
        float2 p=(at+float2(k&1 ? 0.375:-0.125,k&2 ? -0.375:0.125)*(k==0||k==3 ? 1:-1))/n*2-1;
        p=float2(p.x-u[1].x,p.y+u[1].y)*u[1].z;
        float w=dot(u[4].xyz,float3(p,1));
        if(abs(w)<1e-5) {sum+=base;continue;}
        float2 q=float2(dot(u[2].xyz,float3(p,1)),dot(u[3].xyz,float3(p,1)))/w;
        if(edges==1) q=fract(q*0.5+0.5)*2-1;
        else if(edges==2) q=abs(fract((q+1)*0.25)*4-2)-1;
        else if(max(abs(q.x),abs(q.y))>1) {sum+=base;continue;}
        // The mirror folds every second picture over.
        if(edges==2) q=-q;
        float4 s=dry.sample(soft,q*0.5+0.5);
        // Light has no border of its own, so it thins out there. Paper keeps its edge.
        if(edges==0 && now.a<0.5) s*=mix(1.0,smoothstep(1.0,0.84,max(abs(q.x),abs(q.y))),u[1].w);
        sum+=s;
    }
    out.write(mix(now,sum*0.25,saturate(u[0].z)),tid);
}

// Gives the layer the colors of a palette of five, from dark to bright.
static float3 swatch(constant float4 *c,float s) {
    s=saturate(s)*4;int i=min(3,int(s));float f=s-i;
    return mix(c[i].rgb,c[i+1].rgb,f*f*(3-2*f));
}
kernel void recolor(texture2d<float,access::write> out [[texture(0)]],texture2d<float> dry [[texture(1)]],constant float4 *u [[buffer(0)]],constant float4 *colors [[buffer(1)]],uint2 tid [[thread_position_in_grid]]) {
    float2 p=(float2(tid)+0.5)/u[0].x*2-1;
    float4 now=dry.sample(soft,uv(p));
    float3 c=max(0.0,now.rgb);
    float amount=u[1].x,slide=(u[1].y-1)*0.5,contrast=u[1].z,flow=u[1].w*u[0].y*0.125;
    float light=dot(c,float3(0.30,0.55,0.15)),top=max(c.r,max(c.g,c.b)),lift=mix(light,top,0.5);
    // Around the middle of the range, so that dark stays dark.
    lift=saturate(0.5+(pow(saturate(lift),0.85)-0.5)*max(0.05,contrast));
    float s=lift;int from=int(colors[5].y);
    float3 wear;
    if(from==0) {
        s+=slide+flow;
        s=slide==0 && flow==0 ? s:abs(fract(s*0.5)*2-1);
        s=slide==0 && flow==0 ? s:1-s;
        wear=swatch(colors,s);
        // Dark parts take the color, but stay as dark as they were.
        if(now.a<0.5) wear*=mix(min(1.0,1.25*light/max(1e-3,dot(wear,float3(0.30,0.55,0.15)))),1.0,smoothstep(0.12,0.50,lift));
    }else{
        s=from==1 ? length(p)*0.72:from==2 ? p.x*0.5+0.5:0;
        if(from==3) {
            float low=min(c.r,min(c.g,c.b)),d=max(1e-4,top-low);
            float h=top==c.r ? (c.g-c.b)/d:top==c.g ? 2+(c.b-c.r)/d:4+(c.r-c.g)/d;
            s=fract(h/6+1);
        }
        s=1-abs(fract((s+slide+flow)*0.5)*2-1);
        // The bright half of the palette, as strong as the picture is there.
        wear=swatch(colors,0.30+0.62*s);
        wear=wear/max(0.2,max(wear.r,max(wear.g,wear.b)))*lift;
        wear=mix(wear,float3(lift),smoothstep(0.75,1.0,lift)*0.55);
    }
    if(amount>1) {float g=dot(wear,float3(0.30,0.55,0.15));wear=max(0.0,g+(wear-g)*(1+0.8*(amount-1)))*(1+0.15*(amount-1));}
    c=mix(c,wear,min(1.0,amount)*colors[5].x);
    out.write(float4(mix(now.rgb,saturate(c),saturate(u[0].z)),now.a),tid);
}
