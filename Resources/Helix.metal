#include <metal_stdlib>
using namespace metal;

// One plate per instance. Back-to-front ordering gives the contours real
// occlusion, including the negative spaces between the helical columns. Up to
// forty plates lie over each other, so their solid middles are drawn first and
// only leave the front one. Then come the whole plates, where they still show.
struct Plate {
    float4 position [[position]];
    float2 uv;
    float3 pigment;
    float4 light;
    float3 shape;
};
float2 rot(float2 p, float a) {
    float s=sin(a), c=cos(a);
    return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}
float3 wheel(float t) {
    return 0.52+0.48*cos(6.2831853*(t+float3(0,-0.333333,0.333333)));
}
// `core` is how far out the plate is solid for certain.
static Plate plate(uint id,float2 uv,bool middle,constant float4 *u) {
    const float pi=3.14159265;
    float t=u[0].x, punch=u[1].x, twist=u[1].y, petals=u[1].z;
    float fold=u[2].x, wave=u[2].y, hex=u[2].w;
    float hot=u[3].x, cool=u[3].y, spectrum=u[3].z, rim=u[3].w;
    float spacing=u[0].w;
    int arm=id%8;
    float phase=float(arm)*pi/4;
    float thick=arm%2==0 ? 1.0:smoothstep(0.07,0.88,petals);
    float z=(float(id/8)-fract(t*16.0)-512.0)/76.0;
    float r=exp(z)*2.52;
    float d=log(r);
    float a=phase + t*pi*0.25 + d*(2.10+twist*1.05+petals*0.82)
         + (0.13+wave*0.29)*sin(d*3.3-t*pi*0.5+phase*2.0)
         + 0.12*wave*sin(8.0*d+t*pi+phase*3.0);
    float beat=cos(d*5.0-t*pi);
    r*=1.0+0.1*sin(phase*3.0+3*d+t*pi*0.25)+0.32*punch*(0.5+0.5*beat);
    float roll=sin(2.7*d+t*pi*0.25+phase*2.0);
    float tilt=0.28+0.43*roll+0.20*sin(t*pi*0.5+phase)+0.68*fold;
    float lobe=(0.48+0.155*roll+0.08*wave*beat)*(1.0-0.765*petals);
    float2 radius=float2(lobe,0.28-0.21*petals)*(0.85+0.15*cos(d*4.0+phase+t*pi*0.25));
    radius*=max(0.18,u[0].z)*thick;
    radius.y*=mix(1.0,0.28+0.84*abs(sin(5.0*d+phase+t*pi*0.5)),petals);
    float fade=clamp(r*45.0,0.0,1.0)*smoothstep(0.0,0.25,thick);
    if(middle) {
        // An edge is as soft as a pixel is wide.
        float core=0.999-2.32/(abs(r)*min(radius.x,radius.y)*u[4].w);
        uv*=fade<1 || core<0.35 ? 0.0:core/mix(1.0,max(abs(uv.y),dot(abs(uv),float2(0.8660254,0.5)))/0.868,hex);
    }
    float2 center=rot(float2(r*spacing,0),a);
    float2 p=center+rot(uv*r*radius,a+tilt);
    float sweep=0.5+0.5*sin(d*4.3+phase*3.0+t*pi*0.5);
    float shine=cos(d*3.02+phase*2.0-t*pi*0.25);
    float hue=u[4].x+0.17*sin(d*2.28+phase+0.785398*t)+0.052*sin(5.2*d+phase*3.0-t*pi*0.25);
    float3 paint=wheel(hue);
    paint=mix(paint,wheel(0.59+0.135*sin(3*d+phase+t*pi*0.25)),cool);
    paint=mix(paint,wheel(0.035+0.082*sin(d*3.1+phase+0.785398*t)),hot);
    paint=mix(paint,wheel(phase/6.2831853+0.18*d+0.125*t),spectrum);
    float lit=0.09+0.92*pow(sweep,1.28)+0.48*pow(max(0.0,shine),6.0);
    lit*=0.83+0.17*sin(2.0*a-0.785398*t);
    float3 base=mix(paint*paint,paint,0.42)+float3(0.006,0.001,0.014);
    Plate o;
    o.position=float4(p/1.42,(float(id)+1)/4200.0,1);
    o.uv=uv;
    o.pigment=base*lit;
    o.light=float4(sweep,shine,0.4+0.6*roll,rim);
    o.shape=float3(hex,petals,fade);
    return o;
}
vertex Plate wind(uint v [[vertex_id]],uint id [[instance_id]],constant float4 *u [[buffer(0)]]) {
    return plate(id,float2((v&1)*2.0-1.0,(v>>1)*2.0-1.0)*1.05,false,u);
}
// Twelve corners, with every corner of a hexagon among them.
vertex Plate hub(uint v [[vertex_id]],uint id [[instance_id]],constant float4 *u [[buffer(0)]]) {
    float a=0.5235987756*float(v&1 ? 12-(v+1)/2:v/2);
    return plate(id,float2(cos(a),sin(a)),true,u);
}
fragment half4 enamel(Plate p [[stage_in]]) {
    float2 q=abs(p.uv);
    float hex=max(q.y,dot(q,float2(0.8660254,0.5)))/0.868;
    float f=mix(length(q),hex,p.shape.x);
    float aa=max(fwidth(f),0.0002);
    float alpha=saturate((1.0-f)/aa+0.5)*p.shape.z;
    float filigree=saturate(1.1+0.8*p.light.w-abs(1.0-f)/aa);
    float3 col=p.pigment*(0.82+0.18*(1.0-f*f)+0.24*p.uv.x);
    float reflect=pow(saturate(0.5+0.5*p.light.y),9.0);
    col+=(0.25+0.52*p.light.w)*reflect*float3(0.84,0.94,1.0);
    float edge=(0.09+0.79*pow(p.light.x,3.0)+p.light.w*0.88)*(1.0-0.58*p.shape.y);
    col+=filigree*(float3(0.7,0.86,1.0)+p.pigment)*edge;
    return half4(half3(col),half(alpha));
}
float2 mulC(float2 a,float2 b){return float2(a.x*b.x-a.y*b.y,a.y*b.x+a.x*b.y);}
kernel void optics(texture2d<float,access::write> out [[texture(0)]],
                   texture2d<float> plates [[texture(1)]],texture2d<float> mist [[texture(2)]],
                   texture2d<float,access::read> under [[texture(3)]],
                   constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    constexpr sampler sam(coord::normalized,address::clamp_to_edge,filter::linear);
    float2 uv=(float2(tid)+0.5)/float(out.get_width());
    float2 p=2.0*uv-1.0;
    float t=u[0].x, split=u[1].w, trio=u[2].z, fold=u[2].x, wave=u[2].y;
    p=rot(p,0.26*sin(t*0.785398)+0.48*split);
    p.y*=1.0+fold*0.65;
    p.x*=1.0-0.36*fold;
    p+=wave*0.065*sin(8.7*p.yx+float2(t,-t)*3.14159);
    float2 z=rot(p,t*0.392699);
    float2 pair=mulC(z,z)-float2(0.29,0.0);
    float2 triple=mulC(p,mulC(p,p)-float2(0.40,0.08*sin(t*0.785398)))*1.55;
    float2 w=mix(p,pair,split);
    w=mix(w,triple,trio);
    float r=max(0.0001,length(w));
    float a=atan2(w.y,w.x);
    w=rot(w,0.082*sin(3.0*a+t*0.785398+1.8*r)+0.13*wave*sin(6*a-1.570796*t));
    w*=1.0+0.048*sin(5*a+t*0.785398)+0.16*fold*cos(2*a+t*0.785398);
    float m=max(0.001,length(w));
    float zoom=(0.97-0.28*u[1].x)/(0.88+0.12*u[0].y);
    w*=zoom;
    m=length(w);
    if(m>1.04) w*=(1.04+0.34*(1.0-exp(-(m-1.04)/0.34)))/m;
    float2 st=0.5+w*0.5/1.42;
    float3 col=plates.sample(sam,st).rgb;
    float3 haze=mist.sample(sam,st).rgb;
    col+=haze*(0.12+u[3].w*0.23);
    col*=u[4].y;
    col=1.0-exp(-col*1.94);
    col=mix(float3(dot(col,float3(0.26,0.58,0.16))),col,1.18);
    col=pow(max(float3(0),col),float3(0.69));
    col*=1.0-0.10*dot(uv-0.5,uv-0.5);
    if(u[4].z>0.5) {
        float3 other=under.read(tid).rgb;
        col=1.0-(1.0-col)*(1.0-other);
    }
    out.write(float4(col,1),tid);
}
