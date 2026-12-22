#include <metal_stdlib>
using namespace metal;

// Threads are round-capped line segments. The page texture keeps ink, accent
// and gold apart, so a wipe can recolor them after they are drawn.
struct Segment {float4 ends,look;};
struct Fiber {
    float4 position [[position]];
    float2 at,a [[flat]],b [[flat]];
    float half_width [[flat]];
    float4 tint [[flat]];
};
vertex Fiber stitch(uint v [[vertex_id]],uint i [[instance_id]],constant Segment *list [[buffer(0)]],constant float &n [[buffer(1)]]) {
    Segment s=list[i];
    Fiber o;
    o.a=(s.ends.xy*0.5+0.5)*n;o.b=(s.ends.zw*0.5+0.5)*n;
    float w=s.look.x*n*0.5,thin=min(1.0,w/0.5);
    o.half_width=max(w,0.5);
    float2 d=o.b-o.a;
    float l=length(d);
    d=l>1e-4 ? d/l:float2(1,0);
    float r=o.half_width+1;
    float2 side=float2(-d.y,d.x)*(v&1 ? r:-r);
    o.at=(v&2 ? o.b+d*r:o.a-d*r)+side;
    o.position=float4(o.at.x/n*2-1,1-o.at.y/n*2,0,1);
    float accent=saturate(s.look.y),gold=saturate(s.look.z);
    // Below one pixel a thread gets fainter, not thinner.
    float a=s.look.w*max(thin,0.35);
    o.tint=float4(max(0.0,1-accent-gold),accent,gold,1)*a;
    return o;
}
fragment float4 strand(Fiber f [[stage_in]]) {
    float2 d=f.b-f.a,p=f.at-f.a;
    float u=saturate(dot(p,d)/max(dot(d,d),1e-6));
    return f.tint*saturate(f.half_width+0.5-length(p-d*u));
}
kernel void mount(texture2d<float,access::write> out [[texture(0)]],texture2d<float,access::read> threads [[texture(1)]],
                  texture2d<float,access::read> under [[texture(2)]],constant float4 *u [[buffer(0)]],
                  uint2 tid [[thread_position_in_grid]]) {
    float n=u[0].x;
    float2 p=(float2(tid)+0.5)/n*2-1;
    float r=length(p);
    // Two circles leave the middle: the first brings the negative, the second
    // takes it away again.
    float on=u[0].z<=0 ? 0:saturate((u[0].z-r)*n*0.5+0.5);
    float off=u[0].w<=0 ? 0:saturate((u[0].w-r)*n*0.5+0.5);
    float negative=mix(mix(u[5].w,1.0,on),0.0,off);
    float4 t=threads.read(tid);
    float3 day=u[1].rgb*(1-t.a)+u[2].rgb*t.r+u[3].rgb*t.g+u[4].rgb*t.b;
    float3 night=u[5].rgb*(1-t.a)+u[6].rgb*t.r+u[7].rgb*t.g+u[8].rgb*t.b;
    float3 col=mix(day,night,negative);
    if(u[0].y>0.5) {
        // Other instruments sit on top, as they do on a Rosette sheet.
        float3 other=under.read(tid).rgb;
        float over=smoothstep(0.02,0.75,max(other.r,max(other.g,other.b)));
        col=mix(col,other,over);
    }
    out.write(float4(saturate(col),1),tid);
}
