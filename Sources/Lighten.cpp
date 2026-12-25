// Lighter versions of a model for when it is small in the picture. Triangles
// go away edge by edge, those first whose loss is seen least. A corner only
// ever moves onto a neighbor, so every version shares the corners of the whole
// model, and with them its colors and its motion.
//
// How much a fold changes is measured as Garland and Heckbert do it, with
// colors and light as Hoppe does it.
#include "Bridge.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <unordered_map>
#include <vector>
namespace {
struct V {float x,y,z;};
V operator-(V a,V b) {return {a.x-b.x,a.y-b.y,a.z-b.z};}
V cross(V a,V b) {return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
float dot(V a,V b) {return a.x*b.x+a.y*b.y+a.z*b.z;}
float length(V a) {return std::sqrt(dot(a,a));}
// The sum of squared distances to planes, times how large those were.
struct Q {
    float xx=0,yy=0,zz=0,xy=0,xz=0,yz=0,x=0,y=0,z=0,c=0,w=0;
    void add(V n,float d,float k) {
        xx+=k*n.x*n.x;yy+=k*n.y*n.y;zz+=k*n.z*n.z;xy+=k*n.x*n.y;xz+=k*n.x*n.z;yz+=k*n.y*n.z;
        x+=k*n.x*d;y+=k*n.y*d;z+=k*n.z*d;c+=k*d*d;
    }
    void add(const Q &o) {float *a=&xx;const float *b=&o.xx;for(int i=0;i<11;i++) a[i]+=b[i];}
    float at(V p) const {
        return p.x*(p.x*xx+2*(p.y*xy+p.z*xz+x))+p.y*(p.y*yy+2*(p.z*yz+y))+p.z*(p.z*zz+2*z)+c;
    }
};
constexpr int K=5;   // red, green, blue, light, and the way along a stem
struct G {float x=0,y=0,z=0,w=0;};
// How far colors are from what the whole model had at a place.
struct Paint {
    Q q;G g[K];
    void add(const Paint &o) {q.add(o.q);for(int i=0;i<K;i++) {g[i].x+=o.g[i].x;g[i].y+=o.g[i].y;g[i].z+=o.g[i].z;g[i].w+=o.g[i].w;}}
    float at(V p,const float *a) const {
        float e=q.at(p);
        for(int i=0;i<K;i++) e+=a[i]*a[i]*q.w-2*a[i]*(g[i].x*p.x+g[i].y*p.y+g[i].z*p.z+g[i].w);
        return e;
    }
};
struct Key {
    float x,y,z;
    bool operator==(const Key &o) const {return x==o.x && y==o.y && z==o.z;}
};
struct Mix {size_t operator()(const Key &k) const {
    uint32_t a[3];std::memcpy(a,&k,12);
    return (a[0]*73856093u)^(a[1]*19349663u)^(a[2]*83492791u);
}};
struct Fold {uint32_t from,to;float cost;};
}
// `at`: three numbers a corner, for each of `poses` moments of the model's
// motion: what is flat at rest may bend later. `paint`: five a corner, scaled so that a change
// of 1 is as bad as moving the surface by that distance. `faces`: `count`
// corners of triangles. `goals`: how many triangles each version should have.
// Each version is `count` numbers in `out`, where triangles that are gone are
// all ones, and `errors` says how far it is from the model.
void lighten(const float *at,int poses,const float *paint,int corners,const unsigned *faces,int count,const int *goals,int versions,unsigned *out,float *errors) {
    const V *p=(const V *)at;
    const uint32_t none=0xffffffffu;
    std::vector<uint32_t> tri(faces,faces+count),place(corners);
    // Corners at one place belong together, even if they are lit differently.
    {
        std::unordered_map<Key,uint32_t,Mix> seen;seen.reserve(corners*2);
        for(int i=0;i<corners;i++) place[i]=seen.emplace(Key{p[i].x,p[i].y,p[i].z},(uint32_t)i).first->second;
    }
    std::vector<Q> shape((size_t)corners*poses);std::vector<Paint> look(corners);
    int living=0;
    for(int t=0;t<count;t+=3) {
        uint32_t a=tri[t],b=tri[t+1],c=tri[t+2];
        if(place[a]==place[b] || place[b]==place[c] || place[a]==place[c]) {tri[t]=tri[t+1]=tri[t+2]=none;continue;}
        living++;
        for(int m=0;m<poses;m++) {
            const V *o=p+(size_t)m*corners;
            V n=cross(o[b]-o[a],o[c]-o[a]);float area=length(n);
            if(area<=0) continue;
            n={n.x/area,n.y/area,n.z/area};
            Q q;q.add(n,-dot(n,o[a]),area);q.w=area;
            for(int k=0;k<3;k++) shape[(size_t)place[tri[t+k]]*poses+m].add(q);
        }
        V u=p[b]-p[a],v=p[c]-p[a];float area=length(cross(u,v));
        if(area<=0) continue;
        // Each color as a slope across the triangle.
        float d00=dot(u,u),d01=dot(u,v),d11=dot(v,v),den=d00*d11-d01*d01,inv=den==0 ? 0:1/den;
        Paint o;o.q.w=area;
        for(int k=0;k<K;k++) {
            float a0=paint[a*K+k],a1=paint[b*K+k]-a0,a2=paint[c*K+k]-a0,s=(d11*a1-d01*a2)*inv,r=(d00*a2-d01*a1)*inv;
            V g={u.x*s+v.x*r,u.y*s+v.y*r,u.z*s+v.z*r};float w=a0-dot(g,p[a]);
            o.q.add(g,w,area);o.g[k]={g.x*area,g.y*area,g.z*area,w*area};
        }
        for(int k=0;k<3;k++) look[tri[t+k]].add(o);
    }
    std::vector<uint32_t> first(corners+1),around;
    auto gather=[&] {
        std::fill(first.begin(),first.end(),0);
        for(uint32_t c:tri) if(c!=none) first[place[c]+1]++;
        for(int i=0;i<corners;i++) first[i+1]+=first[i];
        around.resize(first[corners]);
        std::vector<uint32_t> next(first.begin(),first.end()-1);
        for(int t=0;t<count;t+=3) if(tri[t]!=none) for(int k=0;k<3;k++) around[next[place[tri[t+k]]]++]=t;
    };
    gather();
    // An open edge has to stay where it is, or leaves would shrink.
    for(int t=0;t<count;t+=3) if(tri[t]!=none) for(int k=0;k<3;k++) {
        uint32_t a=place[tri[t+k]],b=place[tri[t+(k+1)%3]];int shared=0;
        for(uint32_t i=first[a];i<first[a+1];i++) {
            const uint32_t *s=&tri[around[i]];
            for(int j=0;j<3;j++) if(place[s[j]]==b) {shared++;break;}
        }
        if(shared!=1) continue;
        for(int i=0;i<poses;i++) {
            const V *o=p+(size_t)i*corners;
            V e=o[b]-o[a],n=cross(o[tri[t+1]]-o[tri[t]],o[tri[t+2]]-o[tri[t]]),m=cross(e,n);float l=length(m),long2=dot(e,e);
            if(l<=0) continue;
            m={m.x/l,m.y/l,m.z/l};
            Q q;q.add(m,-dot(m,o[a]),long2*10);q.w=long2*0.1f;
            shape[(size_t)a*poses+i].add(q);shape[(size_t)b*poses+i].add(q);
        }
    }
    std::vector<uint8_t> busy(corners);std::vector<Fold> folds;std::vector<uint32_t> wedge(corners,none),mapped;
    // Every corner at `a` needs a partner at `b` on its own side of a seam.
    auto pair=[&](uint32_t a,uint32_t b) {
        mapped.clear();
        for(uint32_t i=first[a];i<first[a+1];i++) {
            const uint32_t *s=&tri[around[i]];
            uint32_t x=none,y=none;
            for(int j=0;j<3;j++) {if(place[s[j]]==a) x=s[j];if(place[s[j]]==b) y=s[j];}
            if(y!=none && wedge[x]==none) {wedge[x]=y;mapped.push_back(x);}
        }
        bool fine=!mapped.empty();
        for(uint32_t i=first[a];i<first[a+1] && fine;i++) {
            const uint32_t *s=&tri[around[i]];
            for(int j=0;j<3;j++) if(place[s[j]]==a && wedge[s[j]]==none) fine=false;
        }
        return fine;
    };
    auto forget=[&] {for(uint32_t x:mapped) wedge[x]=none;};
    // Thin stems have to stay round, or they would vanish seen from the side.
    // They do as long as the two ends of a fold share no neighbors but those
    // across from it.
    std::vector<uint32_t> mark(corners,0);uint32_t stamp=0;
    auto flattens=[&](uint32_t a,uint32_t b) {
        int between=0,common=0;
        stamp+=2;
        for(uint32_t i=first[a];i<first[a+1];i++) {
            const uint32_t *s=&tri[around[i]];bool both=false;
            for(int j=0;j<3;j++) {uint32_t x=place[s[j]];both|=x==b;mark[x]=stamp;}
            between+=both;
        }
        mark[a]=mark[b]=stamp+1;
        for(uint32_t i=first[b];i<first[b+1];i++) {
            const uint32_t *s=&tri[around[i]];
            for(int j=0;j<3;j++) {uint32_t x=place[s[j]];if(mark[x]==stamp) {common++;mark[x]=stamp+1;}}
        }
        return common>between;
    };
    auto turns=[&](uint32_t a,uint32_t b) {
        for(uint32_t i=first[a];i<first[a+1];i++) {
            const uint32_t *s=&tri[around[i]];
            int k=0;while(place[s[k]]!=a) k++;
            uint32_t c=s[(k+1)%3],d=s[(k+2)%3];
            if(place[c]==b || place[d]==b) continue;
            for(int m=0;m<poses;m++) {
                const V *o=p+(size_t)m*corners;
                V x=o[c],y=o[d],n=cross(x-o[a],y-o[a]),l=cross(x-o[b],y-o[b]);
                if(dot(n,l)<=0.25f*length(n)*length(l)) return true;
            }
        }
        return false;
    };
    float worst=0;
    for(int v=0;v<versions;v++) {
        int goal=goals[v];
        for(int round=0;round<64 && living>goal;round++) {
            folds.clear();
            for(int a=0;a<corners;a++) {
                if(first[a]==first[a+1]) continue;
                Fold best={(uint32_t)a,none,1e30f};
                uint32_t tried[48];int tries=0;
                for(uint32_t i=first[a];i<first[a+1];i++) {
                    const uint32_t *s=&tri[around[i]];
                    for(int j=0;j<3;j++) {
                        uint32_t b=place[s[j]];
                        if(b==(uint32_t)a || std::find(tried,tried+tries,b)!=tried+tries) continue;
                        if(tries<48) tried[tries++]=b;
                        float e=0;
                        for(int m=0;m<poses;m++) {const Q &q=shape[(size_t)a*poses+m];e=std::max(e,std::fabs(q.at(p[(size_t)m*corners+b]))/std::max(q.w,1e-20f));}
                        if(e>=best.cost || !pair(a,b)) {if(e<best.cost) forget();continue;}
                        float sum=0,all=0;
                        for(uint32_t x:mapped) {sum+=std::fabs(look[x].at(p[b],paint+wedge[x]*K));all+=look[x].q.w;}
                        forget();
                        e+=sum/std::max(all,1e-20f);
                        if(e<best.cost) {best.cost=e;best.to=b;}
                    }
                }
                if(best.to!=none) folds.push_back(best);
            }
            if(folds.empty()) break;
            std::sort(folds.begin(),folds.end(),[](const Fold &x,const Fold &y){return x.cost<y.cost;});
            // Most folds take two triangles. Do not go much further than needed
            // in one round, as later rounds find better ones.
            size_t need=std::min(folds.size()-1,(size_t)((living-goal)/2+1));
            float limit=folds[need].cost*1.5f+1e-12f;
            std::fill(busy.begin(),busy.end(),0);
            int done=0;
            for(const Fold &f:folds) {
                if(living<=goal || f.cost>limit) break;
                if(busy[f.from] || busy[f.to]) continue;
                // Neighbors have moved, so what was gathered may be old.
                bool old=false;
                for(uint32_t i=first[f.from];i<first[f.from+1] && !old;i++) old=tri[around[i]]==none;
                if(old || turns(f.from,f.to) || flattens(f.from,f.to) || !pair(f.from,f.to)) {if(!old) forget();mapped.clear();continue;}
                for(uint32_t x:mapped) look[wedge[x]].add(look[x]);
                for(int m=0;m<poses;m++) shape[(size_t)f.to*poses+m].add(shape[(size_t)f.from*poses+m]);
                for(uint32_t i=first[f.from];i<first[f.from+1];i++) {
                    uint32_t *s=&tri[around[i]];
                    for(int j=0;j<3;j++) busy[place[s[j]]]=1;
                    for(int j=0;j<3;j++) if(place[s[j]]==f.from) s[j]=wedge[s[j]];
                    if(place[s[0]]==place[s[1]] || place[s[1]]==place[s[2]] || place[s[0]]==place[s[2]]) {s[0]=s[1]=s[2]=none;living--;}
                }
                forget();mapped.clear();
                worst=std::max(worst,f.cost);done++;
            }
            if(!done) break;
            gather();
        }
        std::copy(tri.begin(),tri.end(),out+(size_t)v*count);
        errors[v]=std::sqrt(worst);
    }
}
