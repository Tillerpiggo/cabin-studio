#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace raytracing;

// How much of the sky each corner of a model sees. Worked out once, when a
// model comes in, and stored with its color.
struct Corner {packed_short4 at;packed_short2 normal;packed_uchar4 color,extra;packed_half2 uv;};
static float3 unfold(float2 e) {float3 n=float3(e,1-abs(e.x)-abs(e.y));float t=saturate(-n.z);n.xy+=select(float2(t),float2(-t),n.xy>=0);return normalize(n);}
kernel void openness(device Corner *corners [[buffer(0)]],const device packed_float3 *places [[buffer(1)]],constant float4 &u [[buffer(2)]],
                     primitive_acceleration_structure model [[buffer(3)]],uint i [[thread_position_in_grid]]) {
    // u: how far things still shade each other, how many rays
    float3 n=unfold(float2(corners[i].normal[0],corners[i].normal[1])/32767),at=float3(places[i])+n*u.x*0.004;
    float3 a=normalize(abs(n.y)<0.9 ? cross(n,float3(0,1,0)):cross(n,float3(1,0,0))),b=cross(n,a);
    intersector<> eye;
    eye.assume_geometry_type(geometry_type::triangle);
    float shut=0,turn=fract(sin(float(i)*12.9898)*43758.5453)*6.2831853;
    int count=int(u.y);
    for(int k=0;k<count;k++) {
        float r=sqrt((k+0.5)/count),t=turn+k*2.3999632;
        ray way(at,normalize(a*cos(t)*r+b*sin(t)*r+n*sqrt(max(0.02,1-r*r))),0.0005*u.x,u.x);
        auto hit=eye.intersect(way,model);
        if(hit.type != intersection_type::none) {float d=1-hit.distance/u.x;shut+=d*(2-d);}
    }
    corners[i].color[3]=uchar(round(255*saturate(1-shut/count)));
}
