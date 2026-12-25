#include <metal_stdlib>
using namespace metal;
constant float PI=3.14159265359;
constant float TAU=6.28318530718;
float2 turn(float2 p,float t){float c=cos(t),s=sin(t);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
float2 prism(float2 p,float n) {
    float a=atan2(p.y,p.x), arc=TAU/n;
    a=abs(fract(a/arc+0.5)-0.5)*arc;
    return length(p)*float2(cos(a),sin(a));
}
float line(float f,float width) {
    float aa=max(fwidth(f),0.000015);
    return 1.0-smoothstep(width-aa*0.5,width+aa*0.65,abs(f));
}
float waveLine(float f,float w) {
    float aa=max(fwidth(f),0.00001);
    return (1.0-smoothstep(w-aa*0.4,w+aa*0.65,abs(fract(f+0.5)-0.5)))*(1.0-smoothstep(0.32,0.75,aa));
}
float ring(float2 p,float r,float w){return line(length(p)-r,w);}
float3 spectrum(float hue){return 0.535+0.465*cos(TAU*(hue+float3(0.0,-0.333333,0.333333)));}
float3 enamelColor(float d,float hot,float ultraviolet,float rainbow) {
    float3 base=spectrum(0.255+0.246*sin(d));
    base=mix(base,spectrum(0.073+0.081*sin(d*1.2)),hot);
    base=mix(base,spectrum(0.735+0.19*sin(d)),ultraviolet);
    base=mix(base,spectrum(0.24*d+0.04),rainbow);
    return base*base+0.055*base+0.012;
}
// Perspective rays intersect both sides of a rotating spherical cage.
// Longitude and latitude are measured in object space.
float cage(float2 p,float t,float w,float tilt) {
    float3 eye=float3(0,0,-3.35);
    float3 ray=normalize(float3(p,3.15));
    float b=dot(ray,eye);
    float h=b*b-10.2225;
    float shell=sqrt(max(0.00001,h));
    float wire=0.0;
    for(int side=0;side<2;++side) {
        float3 q=eye+ray*(-b+(side==0 ? -shell:shell));
        q.xy=turn(q.xy,t*0.392699);
        q.yz=turn(q.yz,0.74+0.77*sin(t*0.392699)+tilt);
        q.xz=turn(q.xz,t*0.785398);
        float u=atan2(q.x,q.z)/TAU;
        float v=asin(clamp(q.y,-1.0,1.0))/PI;
        float grid=waveLine(u*28.0,0.025*w)+waveLine(v*16.0,0.033*w);
        grid+=0.50*waveLine(7*u+2.0*v+0.5*sin(v*PI),0.024*w);
        grid+=line(v,0.005*w);
        wire+=grid*(side==0 ? 1.0:0.26);
    }
    return wire*smoothstep(0.0,0.07,h)+line(h,0.005*w);
}
vertex float4 screenQuad(uint i [[vertex_id]]) {
    return float4(i==1 ? 3.0:-1.0,i==2 ? 3.0:-1.0,0.0,1.0);
}
// Both halves mirror each other, across and down. So only the first quarter is
// drawn, and everything after this unfolds it.
fragment half4 lattice(float4 pixel [[position]],constant float4 *u [[buffer(0)]]) {
    float t=u[0].x, beat=t*PI*0.25;
    float hit=u[1].x,spin=u[1].y,globe=u[1].z,radial=u[1].w;
    float portal=u[2].x,bend=u[2].y,tiles=u[2].z,gem=u[2].w;
    float hot=u[3].x,ultraviolet=u[3].y,rainbow=u[3].z,flare=u[3].w;
    float weight=clamp(u[0].z,0.13,3.0);
    float w=0.00185*weight*(1.0+0.84*hit);
    float2 uv=pixel.xy/u[4].w*2.0-1.0;
    float2 p=abs(uv)*(1.0-0.15*hit)*(0.8+0.20*u[0].w);
    float r=length(p);
    float hue=4.0*(u[4].x-0.58)+0.42*sin(beat);
    float2 kale=prism(p,6.0);
    p=mix(p,turn(kale,0.36+0.26*sin(beat)),radial);
    p+=bend*0.095*sin(p.yx*8+beat*2)*sin(p*4.1);
    p=mix(p,abs(fract((p+0.17)*1.46)*2.0-1.0),tiles);
    float2 center=float2(0.50+0.082*cos(beat),0.48+0.065*sin(beat));
    float2 q=p-center;
    float rho=length(q);
    float az=atan2(q.y,q.x);
    float3 dye=enamelColor(hue+3.8*p.x-1.3*p.y,hot,ultraviolet,rainbow);
    float3 counter=enamelColor(3.15+hue+5.0*rho+0.6*sin(beat),hot,ultraviolet,rainbow);
    float3 light=float3(0.003,0.001,0.014)*(0.63+0.3*cos(5*r-beat));
    float3 shell=float3(0);
    float size=0.34+0.082*sin(beat+0.8)+0.14*globe;
    float angle=0.13*sin(beat)+spin*1.1;
    float2 local=turn(q,angle);
    float2 sector=prism(local,6);
    float2 corner=turn(sector,-PI/6);
    // Hexagonal rails and moving signals between inset, castellated edges.
    float radius=sector.x;
    float h=radius/size;
    float aa=w/size;
    float band=waveLine(h*3.0-t*0.125,aa*1.8);
    float edge=line(h-1.04,aa*1.6)+line(h-1.09,aa*0.55);
    float studs=waveLine(sector.y*40,0.19)*line(h-0.993,0.021);
    float gate=ring(corner-float2(size*1.20,0),0.038,w)
              +ring(corner-float2(size*1.20,0),0.017,w*0.8);
    float signal=smoothstep(0.65,0.92,cos(sector.y*14.0-beat*3));
    float rails=(band+studs)*(1.0-smoothstep(1.04,1.06,h))*smoothstep(0.15,0.5,h);
    shell+=dye*(edge+rails*(0.48+signal)+gate);
    shell+=counter*(line(corner.y,w*0.7)*smoothstep(0.13,0.21,rho)+line(radius-size*1.36,w*0.7));
    for(int j=0;j<5;++j){
        float k=float(j);
        float2 m=prism(turn(q,beat*0.5+k*(0.25+0.12*sin(beat))+spin*1.62),3.0);
        float a=0.058+0.014*k+0.009*sin(beat*2.0+k);
        shell+=mix(counter,dye,k*0.2)*line(m.x-a,w*0.72)*(0.67+gem);
    }
    float orb=cage(q/size,t+spin*2.0,weight,gem);
    float3 grid=(orb+ring(q,size*1.075,w*1.1))*enamelColor(hue+5*p.x+1.4*sin(5.0*p.y+beat),hot,ultraviolet,rainbow);
    float3 body=mix(shell,grid*1.16+shell*0.12,globe);
    // Mirrored bevels, stepped inlays and a narrow spine around the hub.
    float2 a=prism(p,4.0);
    float2 b=turn(a,-PI/4);
    float rail=a.x-a.y*0.46+0.033*sin(beat+a.y*4.5);
    float rib=line(rail-0.255,w*1.4)+line(rail-0.229,w*0.52);
    rib+=line(rail-0.20,0.009)*waveLine(a.y*48+t*0.5,0.21);
    float axis=line(p.x-0.033,w*0.7)*smoothstep(0.29,0.4,p.y)+line(p.x-0.061,w*0.58)*step(0.59,p.y);
    float nodes=ring(p-float2(0.055,0.74),0.039,w)+ring(p-float2(0.055,0.74),0.018,w);
    body+=counter*(rib*(0.35+0.7*gem)+axis+nodes)*(1.0-globe*0.67);
    float3 tunnel=float3(0);
    float2 sp=prism(p,8.0);
    float theta=atan2(p.y,p.x);
    float logR=log(max(0.003,r));
    float z=logR*3.4-t*0.5;
    float mask=smoothstep(0.035,0.19,r);
    float stripe=waveLine(theta*12.0/PI,0.035*weight);
    float shaft=waveLine(z,0.021*weight)+waveLine(z+0.13,0.008*weight);
    float dash=waveLine(theta*48/PI,0.27)*waveLine(z+0.068,0.035);
    float twist=sin(12.0*theta+3.0*logR+beat*2.0);
    tunnel+=dye*(shaft*(0.48+0.52*twist)+dash+0.48*stripe);
    tunnel+=counter*waveLine(3.8*logR+0.33*twist-beat,0.022*weight);
    light+=mix(body,tunnel*mask+body*0.18,portal);
    float diamond=abs(b.x)+abs(b.y)*2.6;
    float star=sp.x+abs(sp.y)*mix(1.6,4.0,gem);
    float heart=0.128+0.035*cos(beat)+0.05*hit;
    float nucleus=line(star-heart,w*1.6)+line(star-heart*1.28,w*0.72)+line(diamond-heart*1.1,w);
    nucleus+=ring(p,heart*0.31,w)+ring(p,heart*0.2,w*1.5);
    light+=nucleus*counter+float3(0.2,0.055,0.3)*exp(-r*11);
    light+=dye*line(star-0.63-0.11*sin(beat),1.6*w)*gem;
    light+=counter*exp(-23*abs(r-0.78*hit))*hit*0.65;
    light*=1.0+0.76*flare+0.34*hit;
    return half4(half3(light),1.0h);
}
constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
static float3 unfold(texture2d<float> quarter,float2 uv) {return quarter.sample(s,1-abs(uv*2-1)).rgb;}
kernel void spread(texture2d<float,access::write> out [[texture(0)]],texture2d<float> raw [[texture(1)]],uint2 tid [[thread_position_in_grid]]) {
    out.write(float4(unfold(raw,(float2(tid)+0.5)/float(out.get_width())),1),tid);
}
kernel void radiance(texture2d<float,access::write> out [[texture(0)]],
                     texture2d<float> raw [[texture(1)]],texture2d<float> glow [[texture(2)]],
                     texture2d<float,access::read> under [[texture(3)]],
                     constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    float2 uv=(float2(tid)+0.5)/float(out.get_width());
    float2 d=0.245/float(out.get_width())*float2(1,1);
    float3 col=0.25*(unfold(raw,uv+d)+unfold(raw,uv-d)+unfold(raw,uv+float2(d.x,-d.y))+unfold(raw,uv+float2(-d.x,d.y)));
    col+=glow.sample(s,uv).rgb*(0.79+u[3].w*1.7);
    col=1.0-exp(-col*u[4].y*1.84);
    col=pow(max(col,float3(0.0)),float3(0.68));
    if(u[4].z>0.5) col=1.0-(1.0-col)*(1.0-under.read(tid).rgb);
    out.write(float4(col,1),tid);
}
