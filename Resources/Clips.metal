#include <metal_stdlib>
using namespace metal;

// One moment of a key's clip: a part of the picture, made small and put in its
// place on the sheet.
constexpr sampler soft(coord::normalized,filter::linear,address::clamp_to_edge);
// u[0]: corner and size of the place, in pixels. u[1]: the part of the picture.
// u[2]: how much light to add, looks along each side of a pixel
kernel void tile(texture2d<float,access::write> sheet [[texture(0)]],texture2d<float> picture [[texture(1)]],
                 constant float4 *u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    int n=int(u[2].y);
    float3 sum=0;
    for(int y=0;y<n;y++) for(int x=0;x<n;x++)
        sum+=picture.sample(soft,u[1].xy+u[1].zw*(float2(tid)+(float2(x,y)+0.5)/n)/u[0].zw).rgb;
    sheet.write(float4(1-pow(1-saturate(sum/(n*n)),u[2].x),1),uint2(u[0].xy)+tid);
}
