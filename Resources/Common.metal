#include <metal_stdlib>
using namespace metal;

// What many instruments need: smaller copies of a picture, blurred ones, and
// the way to the screen. Like all kernels these can also run as part of drawing
// passes, see Gpu.Kernel, which Apple's own filters cannot.

constexpr sampler held(filter::linear,address::clamp_to_edge);
constexpr sampler bare(filter::linear,address::clamp_to_zero);

kernel void scale(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],uint2 tid [[thread_position_in_grid]]) {
    out.write(in.sample(held,(float2(tid)+0.5)/float2(out.get_width(),out.get_height())),tid);
}

// One direction of a blur. u: the way, how many taps there are, 1 if there is
// nothing beyond the edge. Taps lie on both sides: how far away, how much.
kernel void blur(texture2d<float,access::write> out [[texture(0)]],texture2d<float> in [[texture(1)]],constant float4 &u [[buffer(0)]],constant float4 *taps [[buffer(1)]],uint2 tid [[thread_position_in_grid]]) {
    float2 size=float2(in.get_width(),in.get_height()),at=(float2(tid)+0.5)/size,way=u.xy/size;
    float4 sum=0;
    if(u.w>0.5) {
        sum=in.sample(bare,at)*taps[0].y;
        for(int i=1;i<int(u.z);i++) sum+=(in.sample(bare,at+way*taps[i].x)+in.sample(bare,at-way*taps[i].x))*taps[i].y;
    }else{
        sum=in.sample(held,at)*taps[0].y;
        for(int i=1;i<int(u.z);i++) sum+=(in.sample(held,at+way*taps[i].x)+in.sample(held,at-way*taps[i].x))*taps[i].y;
    }
    out.write(sum,tid);
}

// Up to three smaller copies in one go, each half as large as the one before.
// All are worked out from the first picture, as if they had been made one by one.
struct Steps {texture2d<float> in;float2 size[4];};
template<int L> struct Step {
    static float4 at(thread const Steps &s,float2 p) {
        float2 from=(p+0.5)*s.size[L-1]/s.size[L]-0.5,f=fract(from),a=from-f,b=min(a+1,s.size[L-1]-1);
        return mix(mix(Step<L-1>::at(s,a),Step<L-1>::at(s,float2(b.x,a.y)),f.x),mix(Step<L-1>::at(s,float2(a.x,b.y)),Step<L-1>::at(s,b),f.x),f.y);
    }
};
template<> struct Step<1> {
    static float4 at(thread const Steps &s,float2 p) {return s.in.sample(held,(p+0.5)/s.size[1]);}
};
kernel void mips(texture2d<float> in [[texture(0)]],array<texture2d<float,access::write>,3> out [[texture(1)]],constant float4 &u [[buffer(0)]],uint2 tid [[thread_position_in_grid]]) {
    Steps s;s.in=in;s.size[0]=float2(in.get_width(),in.get_height());
    for(int i=1;i<4;i++) s.size[i]=max(floor(s.size[i-1]/2),1.0);
    float2 p=float2(tid);
    out[0].write(Step<1>::at(s,p),tid);
    if(u.x>1 && all(p<s.size[2])) out[1].write(Step<2>::at(s,p),tid);
    if(u.x>2 && all(p<s.size[3])) out[2].write(Step<3>::at(s,p),tid);
}

// The finished picture in the middle of the screen, and black beside it.
kernel void show(texture2d<float,access::write> out [[texture(0)]],texture2d<float,access::read> in [[texture(1)]],uint2 tid [[thread_position_in_grid]]) {
    uint2 size=uint2(in.get_width(),in.get_height()),at=tid-(uint2(out.get_width(),out.get_height())-size)/2;
    out.write(all(at<size) ? in.read(at):float4(0,0,0,1),tid);
}
