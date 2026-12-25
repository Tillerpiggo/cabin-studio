// What has to be known about the parts of a model: where it breaks, and which
// of them are hairs, stems and blades.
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
// Parts are made of everything that hangs together.
struct Part {
    V low={1e30f,1e30f,1e30f},high={-1e30f,-1e30f,-1e30f};float area=0;
    float longest() const {return std::max(high.x-low.x,std::max(high.y-low.y,high.z-low.z));}
};
struct Body {
    const V *p;const unsigned *faces;
    // The first corner at the same place. Corners there belong together, even
    // if they are lit differently.
    std::vector<uint32_t> place,up;
    std::vector<Part> parts;
    uint32_t root(uint32_t i) {while(up[i]!=i) {up[i]=up[up[i]];i=up[i];}return i;}
    uint32_t part(int t) {return root(place[faces[3*t]]);}
    V middle(int t) const {return (p[faces[3*t]]+p[faces[3*t+1]]+p[faces[3*t+2]])*(1/3.0f);}
    float area(int t) const {V a=p[faces[3*t]],n=cross(p[faces[3*t+1]]-a,p[faces[3*t+2]]-a);return 0.5f*std::sqrt(dot(n,n));}
    Body(const float *at,int corners,const unsigned *faces,int count):p((const V *)at),faces(faces),place(corners),up(corners),parts(corners) {
        std::unordered_map<uint64_t,uint32_t,Mix> seen;seen.reserve(corners*2);
        for(int i=0;i<corners;i++) {
            uint32_t a[3];std::memcpy(a,p+i,12);
            place[i]=seen.emplace(scramble(a[0]|uint64_t(a[1])<<32)^(uint64_t(a[2])*0x9e3779b97f4a7c15ull),uint32_t(i)).first->second;
            up[i]=i;
        }
        for(int t=0;t<count;t++) {
            uint32_t a=part(t),b=root(place[faces[3*t+1]]),c=root(place[faces[3*t+2]]);
            up[b]=a;up[c]=root(a);
        }
        for(int t=0;t<count;t++) {
            Part &q=parts[part(t)];
            q.area+=area(t);
            for(int k=0;k<3;k++) {
                V a=p[faces[3*t+k]];
                q.low={std::min(q.low.x,a.x),std::min(q.low.y,a.y),std::min(q.low.z,a.z)};
                q.high={std::max(q.high.x,a.x),std::max(q.high.y,a.y),std::max(q.high.z,a.z)};
            }
        }
    }
};
float along(V a,int k) {return k==0 ? a.x:k==1 ? a.y:a.z;}
}
// For every corner of a hair, a stem or a blade: the way there from the middle
// of its strand, which is as long as the strand is wide. 0 for all others. With
// it nothing gets thinner than a pixel, which would leave dashes.
void strands(const float *at,int corners,const unsigned *faces,int count,float *out) {
    Body b(at,corners,faces,count/3);
    std::memset(out,0,size_t(corners)*12);
    // The places of each part that is long and thin.
    std::unordered_map<uint32_t,std::vector<uint32_t>> found;
    std::vector<char> used(corners,0);
    for(int i=0;i<count;i++) used[b.place[faces[i]]]=1;
    for(int i=0;i<corners;i++) {
        if(!used[i]) continue;
        uint32_t r=b.root(i);const Part &q=b.parts[r];
        float l=q.longest();
        if(q.area<0.15f*l*l) found[r].push_back(i);
    }
    V *o=(V *)out;
    for(auto &f:found) {
        const Part &q=b.parts[f.first];
        V d=q.high-q.low;
        const int k=d.x>=d.y && d.x>=d.z ? 0:d.y>=d.z ? 1:2;
        // Half the width of a blade, and a bit more than the width of a tube.
        const float wide=q.area/(2*q.longest()),reach=2.2f*wide,far=6*wide;
        std::vector<uint32_t> &list=f.second;
        std::sort(list.begin(),list.end(),[&](uint32_t a,uint32_t c) {float x=along(b.p[a],k),y=along(b.p[c],k);return x<y || (x==y && a<c);});
        size_t from=0;
        for(size_t i=0;i<list.size();i++) {
            V me=b.p[list[i]];
            while(along(b.p[list[from]],k)<along(me,k)-far) from++;
            // What is around here: its middle, and the way the strand runs.
            V near,sum;int n=0,m=0;float c[6]={0,0,0,0,0,0};
            for(size_t j=from;j<list.size() && along(b.p[list[j]],k)<=along(me,k)+far;j++) {
                V e=b.p[list[j]]-me;float r=dot(e,e);
                if(r>far*far) continue;
                sum=sum+e;m++;
                c[0]+=e.x*e.x;c[1]+=e.y*e.y;c[2]+=e.z*e.z;c[3]+=e.x*e.y;c[4]+=e.x*e.z;c[5]+=e.y*e.z;
                if(r<=reach*reach) {near=near+e;n++;}
            }
            if(n<2) continue;
            near=near*(1.0f/n);sum=sum*(1.0f/m);
            c[0]-=m*sum.x*sum.x;c[1]-=m*sum.y*sum.y;c[2]-=m*sum.z*sum.z;c[3]-=m*sum.x*sum.y;c[4]-=m*sum.x*sum.z;c[5]-=m*sum.y*sum.z;
            V a={k==0 ? 1.0f:0.3f,k==1 ? 1.0f:0.3f,k==2 ? 1.0f:0.3f};
            for(int t=0;t<8;t++) {
                a={c[0]*a.x+c[3]*a.y+c[4]*a.z,c[3]*a.x+c[1]*a.y+c[5]*a.z,c[4]*a.x+c[5]*a.y+c[2]*a.z};
                float l=std::sqrt(dot(a,a));if(l<1e-30f) break;
                a=a*(1/l);
            }
            V w=near*-1.0f;w=w-a*dot(w,a);
            // The fold of a blade lies in its middle and has no side.
            if(dot(w,w)>0.04f*wide*wide) o[list[i]]=w;
        }
    }
    for(int i=0;i<corners;i++) o[i]=o[b.place[i]];
}
// `at`: three numbers a corner. `faces`: the corners of the triangles, first
// those of the whole model and then those of its lighter versions. Version k
// ends at `ends[k]`. `size` is the longest side of the model.
// `out`: four numbers for each triangle. The middle of its shard, then a whole
// number: the luck of the shard, 16 bits, and below it one bit for each side
// of the triangle that is a crack. Side k faces corner k.
void shards(const float *at,int corners,const unsigned *faces,const int *ends,int versions,float size,float *out) {
    const int whole=ends[0]/3;
    Body b(at,corners,faces,whole);
    const std::vector<uint32_t> &place=b.place;
    struct Shard {V sum;float area=0;uint32_t luck=0;};
    std::vector<Shard> list;
    std::unordered_map<uint64_t,int,Mix> known;
    std::vector<int> of(ends[versions-1]/3),near(corners,-1);
    for(int t=0;t<whole;t++) {
        uint32_t r=b.part(t);
        const Part &q=b.parts[r];
        V m=b.middle(t);
        float longest=q.longest();
        uint64_t key=scramble(uint64_t(r)+77);
        // A stem or a hair breaks into a few long pieces.
        if(longest>0.3f*size) key^=nearest(m,size*(q.area<0.15f*longest*longest ? 0.5f:0.24f),key);
        auto made=known.emplace(key,int(list.size()));
        if(made.second) {list.push_back({});list.back().luck=uint32_t(scramble(key)>>48);}
        Shard &s=list[made.first->second];
        float w=b.area(t)+1e-12f;
        s.sum=s.sum+m*w;s.area+=w;of[t]=made.first->second;
        for(int k=0;k<3;k++) near[place[faces[3*t+k]]]=made.first->second;
    }
    // Lighter versions use corners of the whole model and break like it.
    for(size_t t=whole;t<of.size();t++) {
        int x=near[place[faces[3*t]]],y=near[place[faces[3*t+1]]],z=near[place[faces[3*t+2]]];
        of[t]=std::max(0,y==z ? y:x);
    }
    std::unordered_map<uint64_t,int,Mix> sides;
    for(int v=0,from=0;v<versions;from=ends[v]/3,v++) {
        int to=ends[v]/3;
        sides.clear();sides.reserve((to-from)*2);
        auto side=[&](int t,int k) {
            uint64_t x=place[faces[3*t+(k+1)%3]],y=place[faces[3*t+(k+2)%3]];
            return std::min(x,y)<<32|std::max(x,y);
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
