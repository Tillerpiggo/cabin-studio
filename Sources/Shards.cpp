// Where a model breaks. Parts that were made on their own stay whole, and
// whatever is large splits around points strewn through it.
#include "Bridge.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <unordered_map>
#include <vector>
namespace {
struct V {
    float x=0,y=0,z=0;
    V operator+(V b) const {return {x+b.x,y+b.y,z+b.z};}
    V operator-(V b) const {return {x-b.x,y-b.y,z-b.z};}
    V operator*(float k) const {return {x*k,y*k,z*k};}
};
float dot(V a,V b) {return a.x*b.x+a.y*b.y+a.z*b.z;}
V cross(V a,V b) {return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
uint64_t scramble(uint64_t h) {h^=h>>30;h*=0xbf58476d1ce4e5b9ull;h^=h>>27;h*=0x94d049bb133111ebull;return h^(h>>31);}
float part(uint64_t h) {return float(h>>40)/float(1<<24);}
struct Mix {size_t operator()(uint64_t k) const {return scramble(k);}};
// The strewn point next to `p`: one in each cube of a grid, never in its middle.
uint64_t nearest(V p,float cube,uint64_t seed) {
    int x=int(std::floor(p.x/cube)),y=int(std::floor(p.y/cube)),z=int(std::floor(p.z/cube));
    uint64_t best=0;float least=1e30f;
    for(int k=0;k<27;k++) {
        int i=x+k%3-1,j=y+k/3%3-1,l=z+k/9-1;
        uint64_t h=scramble(seed^(uint64_t(uint32_t(i))*73856093u)^(uint64_t(uint32_t(j))*19349663u<<16)^(uint64_t(uint32_t(l))*83492791u<<32));
        V q={(i+part(h))*cube,(j+part(scramble(h+1)))*cube,(l+part(scramble(h+2)))*cube},d=p-q;
        float far=dot(d,d);
        if(far<least) {least=far;best=h;}
    }
    return best;
}
}
// `at`: three numbers a corner. `faces`: the corners of the triangles, first
// those of the whole model and then those of its lighter versions. Version k
// ends at `ends[k]`. `size` is the longest side of the model.
// `out`: four numbers for each triangle. The middle of its shard, then a whole
// number: the luck of the shard, 16 bits, and below it one bit for each side
// of the triangle that is a crack. Side k faces corner k.
void shards(const float *at,int corners,const unsigned *faces,const int *ends,int versions,float size,float *out) {
    const V *p=(const V *)at;
    const int whole=ends[0]/3;
    // Corners at one place belong together, even if they are lit differently.
    std::vector<uint32_t> place(corners);
    {
        std::unordered_map<uint64_t,uint32_t,Mix> seen;seen.reserve(corners*2);
        for(int i=0;i<corners;i++) {
            uint32_t a[3];std::memcpy(a,p+i,12);
            place[i]=seen.emplace(scramble(a[0]|uint64_t(a[1])<<32)^(uint64_t(a[2])*0x9e3779b97f4a7c15ull),uint32_t(i)).first->second;
        }
    }
    // Parts: everything that hangs together.
    std::vector<uint32_t> up(corners);
    for(int i=0;i<corners;i++) up[i]=i;
    auto root=[&](uint32_t i) {while(up[i]!=i) {up[i]=up[up[i]];i=up[i];}return i;};
    for(int t=0;t<whole;t++) {
        uint32_t a=root(place[faces[3*t]]),b=root(place[faces[3*t+1]]),c=root(place[faces[3*t+2]]);
        up[b]=a;up[c]=root(a);
    }
    struct Part {V low={1e30f,1e30f,1e30f},high={-1e30f,-1e30f,-1e30f};float area=0;};
    std::vector<Part> parts(corners);
    auto middle=[&](int t) {return (p[faces[3*t]]+p[faces[3*t+1]]+p[faces[3*t+2]])*(1/3.0f);};
    auto area=[&](int t) {V a=p[faces[3*t]],n=cross(p[faces[3*t+1]]-a,p[faces[3*t+2]]-a);return 0.5f*std::sqrt(dot(n,n));};
    for(int t=0;t<whole;t++) {
        Part &q=parts[root(place[faces[3*t]])];
        q.area+=area(t);
        for(int k=0;k<3;k++) {
            V a=p[faces[3*t+k]];
            q.low={std::min(q.low.x,a.x),std::min(q.low.y,a.y),std::min(q.low.z,a.z)};
            q.high={std::max(q.high.x,a.x),std::max(q.high.y,a.y),std::max(q.high.z,a.z)};
        }
    }
    struct Shard {V sum;float area=0;uint32_t luck=0;};
    std::vector<Shard> list;
    std::unordered_map<uint64_t,int,Mix> known;
    std::vector<int> of(ends[versions-1]/3),near(corners,-1);
    for(int t=0;t<whole;t++) {
        uint32_t r=root(place[faces[3*t]]);
        const Part &q=parts[r];
        V d=q.high-q.low,m=middle(t);
        float longest=std::max(d.x,std::max(d.y,d.z));
        uint64_t key=scramble(uint64_t(r)+77);
        // A stem or a hair breaks into a few long pieces.
        if(longest>0.3f*size) key^=nearest(m,size*(q.area<0.15f*longest*longest ? 0.5f:0.24f),key);
        auto made=known.emplace(key,int(list.size()));
        if(made.second) {list.push_back({});list.back().luck=uint32_t(scramble(key)>>48);}
        Shard &s=list[made.first->second];
        float w=area(t)+1e-12f;
        s.sum=s.sum+m*w;s.area+=w;of[t]=made.first->second;
        for(int k=0;k<3;k++) near[place[faces[3*t+k]]]=made.first->second;
    }
    // Lighter versions use corners of the whole model and break like it.
    for(size_t t=whole;t<of.size();t++) {
        int a=near[place[faces[3*t]]],b=near[place[faces[3*t+1]]],c=near[place[faces[3*t+2]]];
        of[t]=std::max(0,b==c ? b:a);
    }
    std::unordered_map<uint64_t,int,Mix> sides;
    for(int v=0,from=0;v<versions;from=ends[v]/3,v++) {
        int to=ends[v]/3;
        sides.clear();sides.reserve((to-from)*2);
        auto side=[&](int t,int k) {
            uint64_t a=place[faces[3*t+(k+1)%3]],b=place[faces[3*t+(k+2)%3]];
            return std::min(a,b)<<32|std::max(a,b);
        };
        // The first shard at a side, or -1 once another one meets it there.
        for(int t=from;t<to;t++) for(int k=0;k<3;k++) {
            auto s=sides.emplace(side(t,k),of[t]);
            if(!s.second && s.first->second!=of[t]) s.first->second=-1;
        }
        for(int t=from;t<to;t++) {
            const Shard &s=list[of[t]];
            V m=s.sum*(1/s.area);
            uint32_t code=s.luck<<3;
            for(int k=0;k<3;k++) if(sides[side(t,k)]<0) code|=1u<<k;
            out[4*t]=m.x;out[4*t+1]=m.y;out[4*t+2]=m.z;out[4*t+3]=float(code);
        }
    }
}
