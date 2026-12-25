// Eventide. All light transport stays linear until the final exposure pass.
#include <metal_stdlib>
using namespace metal;
using Field=texture3d<float,access::sample>;
using Sky=texture2d<half,access::sample>;
using Target=texture2d<half,access::write>;
constexpr sampler repeatNoise(coord::normalized,address::repeat,filter::linear);
constexpr sampler filtered(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
constexpr sampler linearEdge(coord::normalized,address::clamp_to_edge,filter::linear);
constant float pi=3.14159265;
constant float cycle=pi*.1; // Match the 20-second demo loop.
float n(Field f,float3 p) {return f.sample(repeatNoise,(p+.5f)/64.f,level(0)).x;}
float2 spin(float2 uv,float a) {return float2(uv.x*cos(a)-uv.y*sin(a),uv.x*sin(a)+uv.y*cos(a));}
float sq(float x){return x*x;}
float gauss(float x){return exp(-x*x);}
float cloud(Field f,float3 p){
    float v=0,w=.52;
    for(int i=0;i<6;i++){
        v+=w*n(f,p);
        p=float3(p.y*.8+p.x*.6,p.y*.6-p.x*.8,p.z)*2.08+7.53;
        w*=.5;
    }
    return v;
}
float hash(float2 p){
    float3 a=fract(p.xyx*float3(.1031,.11369,.13787));
    a+=dot(a,a.yzx+19.19);
    return fract((a.x+a.y)*a.z);
}
float stars(float2 p,float seed){
    float2 k=floor(p);
    float l=hash(k+seed);
    float2 d=fract(p)-.12-.76*float2(hash(k+2),hash(k-29));
    return pow(l,18.f)*exp(-dot(d,d)*190);
}
// Eroded mountain relief in view space. Precompute once per resolution.
kernel void relief(Target out [[texture(0)]],Field f [[texture(1)]],uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+.5)/float2(out.get_width(),out.get_height());
    float x=2.5*(uv.x-.5),z=uv.y;
    float2 p=float2(x,z);
    float2 warp=float2(n(f,float3(p*6,1)),n(f,float3(p*6,2)));
    p+=.052*(warp-.5);
    float rough=0,weight=.52,erosion=1;
    p*=float2(4.6,6.1);
    for(int i=0;i<8;i++){
        float ridge=1-abs(2*n(f,float3(p,7))-1);
        rough+=ridge*ridge*weight*erosion;
        weight*=.54;
        erosion=mix(.63,1.16,ridge);
        p=spin(p,.67)*2.04+9.73;
    }
    float flank=pow(abs(x),1.25f);
    float near=.57*flank-.43+.21*gauss(z*6);
    float mid=(.21+.34*flank)*gauss((z-.43)*5.5)-.145;
    mid+=.16*gauss((x+.61)*10)*gauss((z-.46)*9)+.12*gauss((x-.39)*9)*gauss((z-.4)*10);
    float far=(.17+.24*flank)*gauss((z-.84)*7)-.067;
    float h=.79*(max(near,max(mid,far))+(.24+.13*flank)*(rough-.46))-.030-.93*exp(-z*19);
    out.write(half4(h,rough,0,1),id);
}
kernel void ridges(Target out [[texture(0)]],Sky map [[texture(1)]],uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+.5)/float2(out.get_width(),out.get_height());
    float x=uv.x,y=uv.y*1.5;
    float stepZ=1.f/map.get_height(),stepX=1.f/map.get_width();
    if(y>.83){out.write(half4(0),id);return;}
    for(int k=0;k<int(map.get_height());k++){
        float2 q=float2(x,(float(k)+.5)*stepZ);
        float2 data=float2(map.sample(linearEdge,q,level(0)).xy);
        if(data.x<y)continue;
        float gx=float(map.sample(linearEdge,q+float2(stepX,0),level(0)).x-map.sample(linearEdge,q-float2(stepX,0),level(0)).x)/(5*stepX);
        float gz=float(map.sample(linearEdge,q+float2(0,stepZ),level(0)).x-map.sample(linearEdge,q-float2(0,stepZ),level(0)).x)/(2*stepZ);
        float3 normal=normalize(float3(-gx,1,-gz));
        float3 light=normalize(float3((.5-x)*2.5,.68,.52));
        float lit=saturate(dot(normal,light)),shade=1;
        for(int j=1;j<30;j++){
            float d=.002*j*(1+.23*j);
            float2 b=q+d*light.xz/float2(2.5,1);
            float h=map.sample(linearEdge,b,level(0)).x;
            shade=min(shade,saturate(1+8*(data.x+d*light.y-h)/d));
        }
        float snow=smoothstep(.36,.88,normal.y*.5+data.y*.36+y*1.4);
        out.write(half4(lit*shade,normal.y,snow,q.y),id);return;
    }
    out.write(half4(0),id);
}
// A cut through the swirling plasma sheet. The distorted polar coordinate
// keeps the filaments moving around the black disc, down to pixel scale.
float filaments(Field f,float a,float radius,float t){
    float3 p=float3(cos(a),sin(a),0);
    float v=0,w=.54;
    for(int i=0;i<5;i++){
        v+=w*n(f,p*float3(2,2,0)+float3(0,0,radius*38));
        w*=.58; p.xy=spin(p.xy,1.4+.17*sin(cycle*t))*2.1;radius=radius*1.95+.03;
    }
    return v;
}
kernel void firmament(Target out [[texture(0)]],Field f [[texture(1)]],Sky reliefMap [[texture(2)]],Sky grains [[texture(3)]],Sky gas [[texture(4)]],constant float4* u [[buffer(0)]],uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+.5)/float2(out.get_width(),out.get_height());
    float2 p=float2((uv.x-.5)*2.5,uv.y*1.5);
    float t=u[0].x,pulse=u[0].z;
    float3 flare=u[1].rgb;
    float3 sun=float3(1,.235,.039)+flare*1.36;
    float3 mist=float3(.13,.27,.38)+sun*.25;
    float2 q=p-float2(.043*sin(cycle*t),.452+.023*sin(2*cycle*t)-.012*pulse);
    float r=length(q),R=.238+.009*pulse+.009*length(flare);
    float2 z=spin(q,-.214-.07*sin(cycle*t));
    float a=atan2(z.y,z.x);
    float3 sky=float3(.001,.004,.016)+float3(.004,.042,.086)*exp(-p.y*2.5);
    float2 lens=p-q*.017/max(.05,r*r);
    float2 band=spin(lens,.49)*float2(2,5);
    float neb=cloud(f,float3(band,3.3+sin(t*cycle)*.12));
    float haze=cloud(f,float3(band*2+neb*5,sin(t*cycle)*.11+17));
    float veil=smoothstep(.23,.8,neb)*(.13+2.5*sq(haze));
    sky+=float3(.009,.088,.15)*veil+float3(.05,.015,.065)*haze*haze;
    sky+=float3(.54,.81,1.0)*.49*(stars(lens*62,0)*.56+stars(lens*32,11)*2.6+stars(lens*14,9)*4.8);
    sky+=sun*exp(-r*3.4)*(.022+.20*haze+veil*.32);
    float altitude=p.y+.035;
    float fog=cloud(f,float3(p*float2(3,21)+float2(sin(t*cycle)*.17,0),18));
    float dust=exp(-altitude*5.6)*(.16+.79*exp(-abs(p.x)*3));
    sky+=mist*dust*(.6+fog)+sun*gauss((altitude-.17-fog*.04)*6)*fog*.32;
    // Atmospheric light shafts and hot corona.
    float edge=r-R;
    float filament=filaments(f,a+t*cycle-.42*edge,r,t);
    float ray=cloud(f,float3(normalize(q+.0001)*9,sin(t*cycle)*.55+edge*2));
    float3 ember=mix(sun,float3(1,.78,.42)+flare*.35,saturate(filament*1.03-.28));
    float rim=edge-.006*(filament-.5);
    float luminous=(.28+3.2*filament*filament)*(.22+pulse*.39);
    float3 corona=ember*luminous*(exp(-abs(rim)*34)*1.7+exp(-abs(rim)*6.5)*ray*ray*2.7);
    corona+=ember*exp(-abs(rim)*250)*10;
    float arcs=filaments(f,a-t*cycle+edge*2.1,edge*2.35,t);
    corona+=sun*pow(max(0.f,arcs),3.f)*3.2*exp(-abs(edge-.013)*33);
    sky=mix(float3(.0006,.0008,.002)+sun*.009*pow(saturate(r/R),5.f),sky+corona,smoothstep(-.004,.001,edge));
    // A tilted disk, its far side lensed up over the silhouette.
    float back=z.y+.022;
    float dy=back-(back>0 ? .10:0.)*gauss(z.x*4)*smoothstep(.005,.14,back);
    float dr=length(float2(z.x,dy*7));
    float nearSide=smoothstep(-.01,.003,-back);
    float visible=mix(smoothstep(-.004,.006,edge),1.f,nearSide);
    float spread=.007+.032*abs(z.x);
    float detail=filaments(f,atan2(dy*7,z.x)+t*cycle-dr,dr*.51,t);
    float rings=(.18+2.8*detail*detail)*smoothstep(.246,.291,dr)*exp(-max(0.f,dr-.31)*5.5);
    float3 disk=(sun+float3(.3,.25,.09)*exp(-abs(z.x)*2))*rings*2.9;
    sky+=disk*visible*(1+.66*pulse+.21*length(flare));
    sky+=sun*visible*(.18*gauss(back/(spread*2.3))+1.36*gauss(back/(spread*.43)))*exp(-abs(z.x)*2.65);
    if(u[1].w>=2){
        float2 sampleAt=.5+p*float2(.5,-.5);
        float3 blast=float3(grains.sample(linearEdge,sampleAt,level(0)).rgb)+float3(gas.sample(linearEdge,sampleAt,level(0)).rgb);
        sky+=blast*1.35*(1-smoothstep(.967,1.,max(p.y,abs(p.x))));
    }
    float4 rock=float4(reliefMap.sample(linearEdge,uv+float2(.006*sin(t*cycle),0),level(0)));
    if(rock.a>0){
        float snow=rock.b,d=rock.a;
        float3 stone=float3(.0007,.002,.005)+float3(.032,.093,.15)*(snow+.06)*rock.g;
        stone+=(sun+float3(.08,.18,.27))*rock.r*(.04+snow*.62)*(.25+.77*d);
        float3 air=mix(float3(.008,.047,.082),mist,d*d);
        float haze=(.025+pow(d,2.3f)*1.04+.32*exp(-p.y*20))*(.41+.9*fog);
        sky=stone+air*haze+mist*.58*exp(-p.y*17)*(.29+.77*fog)*(.25+.72*d);
    }
    sky+=mist*.075*exp(-p.y*94)*exp(-abs(p.x)*2);
    out.write(half4(half3(sky),1),id);
}
float3 look(Sky s,float2 v){
    return float3(s.sample(linearEdge,float2(.5+v.x/2.5,v.y/1.5),level(0)).rgb);
}
// A spectrum of travelling waves: which way each octave runs, how often it
// repeats and how fast it goes. Every octave turns 2.71+.33*sin(4.3k) further.
constant float4 octaves[13]={
    {0.22000000f,0.97500000f,3.400000f,3.45575192f},
    {-0.60768614f,-0.79356320f,5.304000f,4.39822972f},
    {0.98275866f,0.18223727f,8.274240f,5.34070751f},
    {-0.99949504f,0.00588694f,12.907814f,6.59734457f},
    {0.94577004f,-0.32333268f,20.136190f,8.48230016f},
    {-0.46227260f,0.88618793f,31.412457f,10.36725576f},
    {0.20332985f,-0.97861227f,49.003433f,13.19468915f},
    {0.02250528f,0.99925898f,76.445356f,16.33628180f},
    {-0.69826761f,-0.71515546f,119.254755f,20.42035225f},
    {0.91365174f,0.40529680f,186.037418f,25.44690049f},
    {-0.96494296f,-0.26059564f,290.218371f,31.73008580f},
    {0.90332569f,-0.42781736f,452.740659f,39.89822670f},
    {-0.59616620f,0.80225362f,706.275428f,49.63716393f}};
// Advect each octave along the previous gradient for pointed crests.
// Band-limit with the projected pixel footprint.
float3 swell(float2 loc,float t,float footprint){
    float h=0,amp=.024;
    float2 slope=0;
    for(int k=0;k<13;k++){
        float2 dir=octaves[k].xy;
        float freq=octaves[k].z;
        if(footprint*freq>=3.1)break;
        float phi=freq*dot(loc,dir)+t*octaves[k].w,across;
        float s=sincos(phi,across);
        float mask=1-smoothstep(.5,3.1,footprint*freq);
        float value=exp(1.45*(s-1));
        float2 d=value*1.45*across*dir;
        h+=amp*(value-.4)*mask;
        slope+=amp*freq*d*mask;
        loc+=d*amp*1.72;
        amp*=.59;
    }
    return float3(slope,h);
}
// A number together with how fast it changes across and away over the water.
struct Slope {float v;float2 d;};
Slope operator+(Slope a,Slope b){return {a.v+b.v,a.d+b.d};}
Slope operator+(Slope a,float b){return {a.v+b,a.d};}
Slope operator-(Slope a,float b){return {a.v-b,a.d};}
Slope operator-(Slope a,Slope b){return {a.v-b.v,a.d-b.d};}
Slope operator*(Slope a,Slope b){return {a.v*b.v,a.d*b.v+b.d*a.v};}
Slope operator*(Slope a,float b){return {a.v*b,a.d*b};}
Slope sine(Slope a){float c,s=sincos(a.v,c);return {s,a.d*c};}
Slope cosine(Slope a){float c,s=sincos(a.v,c);return {c,-a.d*s};}
Slope far(Slope a,Slope b){float r=length(float2(a.v,b.v));return {r,(a.d*a.v+b.d*b.v)/max(r,1e-5f)};}
Slope peak(Slope a){float c=saturate(a.v),c3=c*c*c;return {c3*c,a.v>c ? float2(0):a.d*4*c3};}
Slope fall(Slope a,float from,float to){float t=saturate((a.v-from)/(to-from));return {1-t*t*(3-2*t),-a.d*6*t*(1-t)/(to-from)};}
float plain(Slope a){return a.v;}
float sine(float a){return sin(a);}
float cosine(float a){return cos(a);}
float far(float a,float b){return length(float2(a,b));}
float peak(float a){float c=saturate(a);return c*c*c*c;}
float fall(float a,float from,float to){return 1-smoothstep(from,to,a);}
float plain(float a){return a;}
// Seismic amplitude, frequency and phase per band. The frequency of the
// forcing is scaled down to avoid temporal aliasing at display frame rates.
template<typename T> T forceField(T x,T z,float3 amp,float3 k,float3 phase){
    // Uniform band tests eliminate the unused oscillators. A bass note
    // frequently excites only one band.
    T sum=x*0.f;
    if(plain(z)>=13.f)return sum;
    T qx=x,qz=z,r=sum;
    bool fine=amp.z>0 && plain(z)<7.f;
    if(amp.x>0 || amp.y>0 || fine){
        float swing=amp.x*sin(phase.x);
        qx=x+sine(z*3.4f+sine(x*4.22f)+swing)*.06f;
        qz=z+sine(x*3.4f+sine(z*4.22f)+swing)*.06f;
        if(amp.x>0 || amp.y>0)r=far(qx,qz-2.87f);
    }
    if(amp.x>0){
        T wall=sine((z+sine(x*2.7f+phase.x)*.16f)*k.x+phase.x)+sine(r*(k.x*1.45f)-phase.x)*.39f+cosine(x*(k.x*1.82f)-phase.x)*.18f;
        sum=sum+((wall*.094f+peak(wall*.79f)*.082f)*(.79f+.26f*cos(phase.x*2))+sine(x*.91f+z*1.34f)*(.039f*cos(phase.x)))*amp.x;
        qz=qz+wall*(.064f*amp.x);
    }
    if(amp.y>0){
        T a=sine((qx*cos(.48f)-qz*sin(.48f))*k.y+sine(qz*3.7f+phase.y)*.44f+phase.y);
        T b=cosine((qx*sin(.48f)+qz*cos(.48f))*k.y+sine(qx*3.7f+phase.y)*.44f+sine(r*4.3f+phase.y)-phase.y);
        sum=sum+((a+b+a*b*1.29f)*(.039f*(.68f+.33f*sin(phase.y*2)))+cosine(r*k.y-phase.y)*.032f)*amp.y;
    }
    if(fine){
        T sx=qx*k.z+sine(qx*5.8f+phase.z),sz=qz*k.z+sine(qz*5.8f+phase.z);
        T peaks=sine(sx+phase.z)*sine(sz*.88f-phase.z)+sine((sx+sz)*.75f+phase.z)*.44f;
        sum=sum+(peaks*.015f+peak(peaks*.72f)*(cosine(x*4.f+phase.z)*.40f+.65f)*.063f)*fall(z,3.5f,7.f)*amp.z;
    }
    return sum*fall(z,4.f,13.f);
}
float forceField(float2 p,float3 amp,float3 k,float3 phase){return forceField<float>(p.x,p.y,amp,k,phase);}
float3 waveNumbers(constant float4* u){
    return clamp(float3(u[2].y,u[3].y,u[4].y),float3(18,33,80),float3(54,109,210))*float3(.154,.21,.265);
}
float3 amplitudes(constant float4* u){
    float3 a=float3(u[2].x,u[3].x,u[4].x);
    return a/max(1.f,dot(a,float3(.50,.49,.46)));
}
// The bass waves as the camera sees them: across by column of the picture, down
// by how close the water is, with more rows for the water far away. A viewing
// ray runs straight down this picture, so the waves are worked out once for each
// of its points and never by the rays. Height first, then the slopes.
float nearest(float3 amp){return 1.045/(1-dot(amp,float3(.32,.18,.115)));}
constant float WIDE=1.004;
kernel void rise(texture2d<float,access::write> out [[texture(0)]],constant float4* u [[buffer(0)]],uint2 id [[thread_position_in_grid]]){
    float3 amp=amplitudes(u);
    float2 at=(float2(id)+.5)/float2(out.get_width(),out.get_height());
    float close=sq(at.y)*nearest(amp);
    Slope x={(at.x*2-1)*WIDE/close,float2(1,0)},z={1.42f/close,float2(0,1)};
    Slope h=forceField<Slope>(x,z,amp,waveNumbers(u),float3(u[2].z,u[3].z,u[4].z));
    out.write(float4(h.v,h.d,1),id);
}
// Find the closest water intersection along the viewing ray instead of
// stretching a flat reflection. Steep waves can occlude their own troughs.
float3 waterHit(float2 ray,float3 amp,float3 k,float3 phase,texture2d<float> map){
    float range=dot(amp,float3(.32,.18,.115));
    if(ray.y*(1-range) >= (amp.x+amp.y==0 ? 7.01:13.01))return 0;
    // Constrain each march step by the shortest excited wavelength and
    // the distance travelled on this specific viewing ray. A fixed step
    // count missed the frontmost crest and exposed rows of hidden troughs.
    float angular=max(amp.x>.001 ? k.x*2:0.,max(amp.y>.001 ? k.y*1.7:0.,amp.z>.001 ? k.z*1.5:0.));
    float steps=clamp(ceil(range*length(ray)*angular*6.),24.,288.);
    // A ray well above the water cannot meet it for a while, because the
    // surface only climbs so fast. Skip the steps in between. The bounds were
    // measured over all phases with a tenth to spare, so the first step under
    // water is the same one a full march finds.
    float fall=2*range/steps;
    // Waves also fade out with distance, so a far ray can start lower down.
    float closest=ray.y*(1-range);
    float fade=1-smoothstep(4.,13.,closest);
    float3 calm=amp*float3(1,1,1-smoothstep(3.5,7.,closest));
    // Two of the bands swell and shrink as a whole over their phase.
    float2 now=float2((.79+.26*cos(phase.x*2))/1.05,.68+.33*sin(phase.y*2));
    float climb=dot(calm,float3(k.x*.46*now.x+.07,k.y*(.19*now.y+.038),k.z*.185))*fade+.25*range;
    float3 tall=calm*float3(.25*now.x+.042,.133*now.y+.034,.095)*fade;
    float crest=tall.x+tall.y+tall.z;
    float stride=1/max(1e-6f,fall*(1+length(ray)*climb));
    // Where the ray runs in the picture of the waves.
    float down=1.42/(ray.y*nearest(amp)),across=ray.x*.71/(ray.y*WIDE)+.5;
    float hi=-range,lo=-range,under=0;
    for(int i=max(1,int((range-crest)/fall));i<=int(steps);){
        float h=range*(1-2*float(i)/steps),clear=h-map.sample(linearEdge,float2(across,sqrt(down/(1-h))),level(0)).x;
        if(clear<0){lo=h;under=clear;hi=range*(1-2*float(i-1)/steps);break;}
        i+=max(1,int(clear*stride));
    }
    if(under<0){
        // Between two steps the water is nearly straight.
        float over=hi-map.sample(linearEdge,float2(across,sqrt(down/(1-hi))),level(0)).x;
        if(over>0){
            for(int j=0;j<3;j++){
                float h=(lo*over-hi*under)/(over-under),clear=h-map.sample(linearEdge,float2(across,sqrt(down/(1-h))),level(0)).x;
                if(clear<0){lo=h;under=clear;over*=.5;}else{hi=h;over=clear;under*=.5;}
            }
            hi=(lo*over-hi*under)/(over-under);
        }
    }
    return float3(map.sample(linearEdge,float2(across,sqrt(down/(1-hi))),level(0)).yz,hi);
}
float3 lakeRay(float2 p,float size,Sky sky,Field f,texture2d<float> map,constant float4* u){
    float t=u[0].x,wind=u[0].y,beat=u[0].z;
    float3 ray=normalize(float3(p,1.42));
    float2 surface=-ray.xz/ray.y;
    float3 amp=amplitudes(u);
    float3 phase=float3(u[2].z,u[3].z,u[4].z);
    float3 waves=0;
    if(any(amp>.0001)&&surface.y<16){
        waves=waterHit(surface,amp,waveNumbers(u),phase,map);
        surface*=1-waves.z;
    }
    float footprint=surface.y*surface.y*1.35/size;
    float chop=(.13+.66*wind)*(1+.22*beat);
    float3 sea=swell(surface,t,footprint)*chop;
    surface*=1-sea.z;
    sea=swell(surface,t,footprint)*chop;
    float turbulence=n(f,float3(surface*13+float2(cos(t*cycle),0)*3,sin(t*cycle)*4.8));
    float2 slope=sea.xy+.42*waves.xy/(1+.14*length(waves.xy));
    float3 foam=0;
    if(any(amp>.0001)){
        float energy=dot(amp,float3(.92,1.6,2.9));
        float crest=saturate(waves.z*5.38*(1+.61*amp.y+1.34*amp.z));
        float curl=smoothstep(.15,1.3,length(waves.xy));
        float3 tint=u[5].rgb;
        float flecks=n(f,float3(surface*float2(42,65),.24*t));
        float spume=smoothstep(.45,.82,.52*turbulence+.48*flecks);
        float key=pow(crest,4.f)*(.027+.29*spume)+.158*curl*curl*spume;
        float scars=.065*crest*crest+.15*spume*curl*crest;
        foam+=u[5].w*(tint*(key*1.72+scars)+float3(.58,.88,1.)*(scars*key*2))*(.49+.17*energy);
    }
    float2 at=surface+sea.xy*.068;
    for(int k=0;k<int(u[0].w);k++){
        float4 d=u[6+k*2],color=u[7+k*2];
        float a=d.z;
        bool big=d.w>0;
        float2 delta=at+sea.xy*.049-d.xy;
        float dist=length(delta);
        float radius=big ? 1.56*log(1+1.7*a):.69*log(1+2.1*a);
        float wave=(dist-radius)*(big ? 16:34);
        float fade=exp(-a*1.74)*smoothstep(0.,.09,a+.02)*(1-smoothstep(.012,.09,footprint));
        float energy=fade*exp(-abs(wave)*.4);
        slope+=delta/max(dist,.012)*sin(wave)*energy*abs(d.w)*.51;
        float caustic=gauss(wave*1.52)+.39*gauss((wave+5.35)*1.27)+.15*gauss(wave+10);
        float glitter=smoothstep(.27,.95,turbulence);
        foam+=color.rgb*fade*(.18*exp(-abs(wave)*.24)+caustic*(.19+glitter*7))*1.4;
        foam+=color.rgb*exp(-a*7)*gauss(dist*6)*3;
    }
    float3 normal=normalize(float3(-slope.x,1,-slope.y));
    float3 reflection=reflect(ray,normal);
    float2 uv=reflection.xy*1.42/max(reflection.z,.26);
    uv.y=abs(uv.y);
    float fresnel=.045+.955*pow(1-saturate(dot(-ray,normal)),5.f);
    // Prefilter reflected radiance before sampling. Avoid a subpixel
    // slice of the bright plasma ring overwhelming a whole output pixel.
    float rough=clamp(.003+.011*chop+.011*length(slope)+.012*amp.z+.006*amp.y,.003,.045);
    float lod=log2(max(1.f,rough*float(sky.get_width())*.40));
    float3 light=float3(sky.sample(filtered,float2(.5+uv.x/2.5,uv.y/1.5),level(lod)).rgb);
    float3 deep=float3(.001,.015,.029);
    float3 caustics=float3(.0,.138,.167)*max(0.f,sea.z*25+slope.y*.2)*(.41+.9*turbulence);
    float3 c=light*float3(.82,.93,.96)*(.19+.70*fresnel)+(deep+caustics)*(1-fresnel);
    c+=foam;
    c+=float3(.012,.023,.025)*exp(p.y*15);
    return c;
}
kernel void lake(Target out [[texture(0)]],Sky sky [[texture(1)]],Field f [[texture(2)]],texture2d<float> map [[texture(3)]],constant float4* u [[buffer(0)]],uint2 id [[thread_position_in_grid]]){
    float size=float(out.get_width());
    float2 p=(float2(id)+.5)/size*2-1;
    p.y=.032-p.y;
    if(p.y>=0){out.write(half4(half3(look(sky,p)),1),id);return;}
    // Rotated subpixel samples resolve silhouettes and specular glints in HDR.
    float3 c=0;
    constexpr float2 taps[4]={float2(-.75,.25),float2(.75,-.25),float2(-.25,-.75),float2(.25,.75)};
    for(int i=0;i<4;i++)c+=lakeRay(p+taps[i]/size,size,sky,f,map,u);
    out.write(half4(half3(c*.25),1),id);
}
kernel void develop(Target out [[texture(0)]],texture2d<half,access::read> hdr [[texture(1)]], Sky halo [[texture(2)]],Sky bloom [[texture(3)]],texture2d<half,access::read> base [[texture(4)]],constant float4* u [[buffer(0)]],uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+.5)/float(out.get_width());
    float3 near=float3(halo.sample(linearEdge,uv,level(0)).rgb);
    float3 far=float3(bloom.sample(linearEdge,uv,level(0)).rgb);
    float3 c=float3(hdr.read(id).rgb)+near*.048+far*.083;
    c*=.97*(1.-1.27*dot(uv-.5,uv-.5));
    c=saturate((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14));
    c=pow(c,float3(.45455));
    c+=(hash(float2(id))-.5)*.012;
    if(int(u[1].w)&1) c=max(c,float3(base.read(id).rgb));
    out.write(half4(half3(c),1),id);
}

// One packet of spray per water strike. Compute the ballistic position
// directly from beat age so that paused scrubbing also reconstructs the spray.
struct Dew {
    float4 position [[position]];
    float size [[point_size]];
    float3 tint;
    float defocus;
};
vertex Dew droplets(uint j [[vertex_id]],uint k [[instance_id]],constant float4* u [[buffer(0)]],constant float& pixels [[buffer(1)]]){
    if(k>=uint(u[0].w)){
        float2 seed=float2(float(j),float(k-uint(u[0].w))+67.2);
        float2 p=float2((hash(seed)-.5)*6.6,1.35+hash(seed+13)*4.3);
        float3 amp=amplitudes(u),phase=float3(u[2].z,u[3].z,u[4].z);
        float motion=amp.x>max(amp.y,amp.z) ? phase.x:amp.y>amp.z ? phase.y:phase.z;
        float t=fract(hash(seed+6)+motion/(2*pi));
        float3 kvec=waveNumbers(u);
        float3 startPhase=phase-float3(2*pi*t);
        float h=forceField(p,amp,kvec,startPhase);
        float power=dot(amp,float3(.62,.87,1.5));
        float threshold=dot(amp,float3(.081,.038,.012));
        float chance=hash(seed+19);
        float height=h+4*t*(1-t)*(.026+.53*pow(chance,4.f))*power;
        p.x+=.24*t*(hash(seed+22)-.5);
        float2 ndc=float2(p.x,height-1)*1.42/p.y-float2(0,.032);
        float water=forceField(p,amp,kvec,phase);
        float visible=smoothstep(.0,.037,h-threshold)*smoothstep(.0,.055,height-water);
        float glint=hash(seed-14);
        Dew q;
        q.position=float4(ndc,0,1);
        q.size=max(1.f,(.96+3.02*pow(glint,8.f))*pixels/910);
        q.tint=(u[5].rgb+float3(.87,.46,.19)*glint)*u[5].w*visible*power*(.3+3.1*pow(glint,3.f))*sin(t*pi);
        q.defocus=saturate(abs(p.y-2.6)*.36);
        q.tint*=sq(q.size/max(q.size,3.f));q.size=max(q.size,3.f);
        return q;
    }
    float4 d=u[6+2*k],light=u[7+2*k];
    float2 seed=float2(float(j),d.y*31);
    float rnd=hash(seed),v=hash(seed+11),a=hash(seed+42)*6.283185;
    float strength=min(1.4,abs(d.w));
    bool big=d.w>0;
    float age=d.z-(.085*hash(seed+8));
    float t=age*(big ? 1.1:1.75);
    float speed=(.16+pow(rnd,2.f)*1.56)*(big ? 1.65:1.1);
    float radius=speed*t;
    float2 xz=d.xy+float2(cos(a),sin(a))*radius;
    float vy=(1.14+2.85*pow(v,1.9f))*(1.09-.6*rnd)*sqrt(strength);
    float y=t*(vy-4.7*t);
    float2 ndc=float2(xz.x,y-1)*1.42/max(.1f,xz.y)-float2(0,.032);
    float size=hash(seed+3.13);
    float defocus=saturate(abs(xz.y-2.31)-.67);
    float scale=1.05+3.8*pow(size,8.f)+4*defocus;
    float3 tint=(light.rgb+.18*light.rbg+float3(.47,.29,.11)*light.w*hash(seed+17)*strength)*(.5+2*v);
    float luma=smoothstep(0.,.046,y)*exp(-t*1.9)*(big ? 1.34:.78);
    Dew q;
    q.position=float4(y<=0||age<0||xz.y<.55 ? float2(3):ndc,0,1);
    q.size=max(1.f,scale*pixels/780);
    q.tint=tint*luma/(1+defocus*7);
    q.defocus=defocus;
    q.tint*=sq(q.size/max(q.size,3.f));q.size=max(q.size,3.f);
    return q;
}
fragment half4 glisten(Dew q [[stage_in]],float2 coord [[point_coord]]){
    float r=length(coord-.5)*2;
    float spec=gauss(2.4*r)*2.15+.34*gauss(5*(r-.55));
    float bokeh=(1-smoothstep(.79,1.,r))*(.55+.8*smoothstep(.7,.86,r));
    return half4(half3(q.tint*mix(spec,bokeh,q.defocus)),0);
}
