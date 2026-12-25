#include "Bridge.h"
#include <algorithm>
#include <cmath>
#include <vector>
#include <mutex>
using namespace std;
namespace {
constexpr double hz=48000;
struct Voice {int row=0; double sample=48000, speed=1; float gain=0, decay=1, left=1, right=1; int lane=-1;};
struct Hush {
 int lane=0;
 vector<Gate> points;
 size_t at=0;
 float live=1,now=1;
 float written(double beat){
   if(points.empty()||beat<points[0].t)return 1;
   if(at>=points.size()||points[at].t>beat)at=upper_bound(points.begin(),points.end(),beat,[](double t,const Gate&g){return t<g.t;})-points.begin()-1;
   while(at+1<points.size()&&points[at+1].t<=beat)at++;
   if(at+1==points.size())return points[at].gain;
   auto &a=points[at],&b=points[at+1];
   return a.gain+(b.gain-a.gain)*float((beat-a.t)/(b.t-a.t));
 }
};
struct Oscillator {
 unsigned long long key=0;
 double age=0,gate=0;
 float frequency=0,level=0;
 int patch=0;
 float left=1,right=1;
 int lane=-1;
 float sample(double tick){
   if(level==0)return 0;
   if(age>gate+.22){level=0;return 0;}
   // Deterministic phase with a small downward attack bend. Harmonics
   // keep the fundamental perceptible on smaller Mac speakers.
   float t=float(age);
   if(patch>0){
     float x=6.2831853f*float(remainder(frequency*age,1.0));
     float hi=frequency<4200 ? 1.f:0.f;
     float decay=expf(-float(max(0.,age-gate))*24);
     float y;
     if(patch==1){
        y=sinf(x+.46f*hi*expf(-3*t)*sinf(2*x))+.24f*hi*sinf(2*x)+.14f*hi*sinf(3*x);
        y*=min(1.f,t*140)*(.24f+.76f*expf(-1.65f*t));
     }else if(patch==2){
        y=sinf(x+1.33f*hi*expf(-5*t)*sinf(2*x+.006f*frequency*t*6.283185f))+.24f*hi*sinf(2*x);
        y*=min(1.f,t*220)*(.16f+.84f*expf(-1.97f*t));
     }else{
        y=(sinf(x+.38f*sinf(t*2.4f))+.38f*hi*sinf(2*x+.21f*sinf(t*3.2f)))*min(1.f,10*t)*.73f;
     }
     age+=tick;
     return .48f*level*decay*y;
   }
   float env=min(1.f,t*155)*(.70f+.30f*expf(-7*t))*expf(-23*max(0.f,float(age-gate)));
   float x=6.283185f*float(remainder(frequency*age,1.)+.096*(1-expf(-55*t)));
   float a=sinf(x);
   if(frequency<5000)a+=.37f*sinf(2*x)+(.19f+.15f*expf(-5*t))*sinf(3*x);
   age+=tick;
   return level*env*tanhf(a*1.32f);
 }
};
struct Mixer {
 mutex lock;
 double beat=0, step=2/hz, end=4, rate=hz;
 // How fast the song goes by. Everything it plays drops in pitch with it.
 double speed=1;
 float music=0, drums=1;
 bool loop=true, playing=false;
 // A playhead placed after the area plays on to the end of the song.
 double from=0,to=0;
 bool inside=false;
 vector<Note> events;
 vector<BassNote> bass;
 size_t cursor=0;
 Oscillator synth[24]{},live[24]{};
 unsigned int lastSynth=0,lastLive=0;
 void startBass(const BassNote &n,double offset){
    double seconds=1/(step*hz);
    synth[lastSynth++%24]={0,offset*seconds,n.d*seconds,n.frequency,n.level,n.patch,min(1.f,1-n.pan),min(1.f,1+n.pan),n.lane};
 }
 void resetBass(){
    for(auto &o:synth)o.level=0;
    cursor=0;
    while(cursor<bass.size()&&bass[cursor].t<beat-1e-8){
        auto &n=bass[cursor++];
        if(beat<n.t+n.d+.22*step*hz)startBass(n,beat-n.t);
    }
    if(loop)for(auto &n:bass)if(beat+end<n.t+n.d+.22*step*hz)startBass(n,beat+end-n.t);
 }
 void enter(){inside=to>from&&beat<to-1e-8;}
 // Back to the start of the area. Let go of notes that sound across its end
 // and pick up the ones already sounding where it begins.
 void repeat(double late){
    beat=from+max(0.,late);inside=true;lastClick=int(ceil(beat-1e-6))-1;
    for(auto &o:synth)o.gate=min(o.gate,o.age);
    next=lower_bound(events.begin(),events.end(),from-1e-8,[](const Note&n,double t){return n.t<t;})-events.begin();
    cursor=0;
    while(cursor<bass.size()&&bass[cursor].t<from-1e-8){
        auto &n=bass[cursor++];
        if(from<n.t+n.d)startBass(n,from-n.t);
    }
 }
 size_t next=0;
 // Tracks a Mute effect silences, and how much of every track is heard now.
 vector<Hush> hushed;
 vector<float> heard;
 bool settle=false;
 Hush &hush(int lane){
    for(auto &h:hushed)if(h.lane==lane)return h;
    hushed.push_back({});hushed.back().lane=lane;
    if(int(heard.size())<=lane)heard.resize(lane+1,1.f);
    return hushed.back();
 }
 void follow(){
    for(auto &h:hushed){
      float to=h.live*(playing?h.written(beat):1.f);
      // Written edges are slower than this and are followed exactly. A jump,
      // from a hand or the loop point, takes two milliseconds and never clicks.
      h.now=settle?to:h.now+clamp(to-h.now,-1/96.f,1/96.f);
      heard[h.lane]=h.now;
    }
    settle=false;
 }
 float share(int lane){return lane>=0&&lane<int(heard.size())?heard[lane]:1.f;}
 // Count-in and metronome. A click falls on every beat line.
 double lead=0,counted=0;
 bool click=false;
 int lastClick=-1;
 float clickAge=1,clickHz=0,peak[2]={};
 void tock(int beat,bool accent){lastClick=beat;clickAge=0;clickHz=accent?1760.f:1174.f;}
 vector<float> pcm;
 Voice voices[32];
 int head=0;
 vector<float> bank[3];
 Mixer(){
   unsigned int seed=232;
   float last=0,lp=0;
   for(int i=0;i<24000;i++){
     float t=i/hz;
     seed=1664525*seed+1013904223;
     float noise=float(seed)/2147483648.f-1, high=noise-last;
     last=noise; lp+=.7f*(noise-lp);
     bank[0].push_back(.81f*tanhf(1.8f*sinf(6.283185f*(49*t+1.75f*(1-expf(-58*t)))))*expf(-9*t)+.16f*noise*expf(-350*t));
     bank[1].push_back((.5f*lp*expf(-18*t)+.28f*sinf(6.283185f*(178*t+.41f*(1-expf(-76*t))))*expf(-28*t)));
     bank[2].push_back(.14f*high*expf(-49*t)*min(1.f,2000*t));
   }
 }
 void hit(int row,float v,int tune=0,float duration=.25f,float pan=0,int lane=-1){
   // Resample at the played pitch. A sixteenth at the root plays the
   // original bank exactly. Changing length adjusts the decay envelope.
   double rate=exp2(tune/12.);
   float shape=clamp(.25f/duration,.5f,16.f)-1.f;
   float decay=expf(-shape*float(rate)*(row==0?9:row==1?18:49)/hz);
   voices[head++%32]={row,0,rate,v,decay,min(1.f,1-pan),min(1.f,1+pan),lane};head%=32;
 }
 void seek(){next=lower_bound(events.begin(),events.end(),beat-1e-8,[](const Note&n,double t){return n.t<t;})-events.begin();}
};
}
void *newMixer(){return new Mixer;}
void freeMixer(void *p){delete (Mixer*)p;}
#define LOCK auto &m=*(Mixer*)p;lock_guard<mutex> guard(m.lock)
void updateMix(void *p,const Note *notes,int count,double bpm,double length,bool loop,float backing,float kit){
 vector<Note> e;if(count)e.assign(notes,notes+count);
 LOCK;
 m.events.swap(e);m.end=length;m.step=bpm/60/hz;m.loop=loop;m.music=backing;m.drums=kit;m.seek();
}
void setBass(void *p,const BassNote *notes,int count){
 vector<BassNote> data;
 if(count)data.assign(notes,notes+count);
 LOCK;m.bass.swap(data);m.resetBass();
}
void keyBass(void *p,unsigned long long token,float frequency,float level,float duration,int patch){
 LOCK;
 if(level<=0){
    for(auto &o:m.live)if(o.key==token||!token){
        // A recorded key hands its release to the timeline oscillator.
        if(duration<0)o.level=0;
        else o.gate=min(o.gate,o.age);
    }
 }else m.live[m.lastLive++%24]={token,0,duration,frequency,level,patch};
}
void soundtrack(void *p,const float *samples,int frames,double rate){
 vector<float> data;if(frames)data.assign(samples,samples+2*frames);
 LOCK;m.pcm.swap(data);m.rate=rate;
}
void strikeTuned(void *p,int row,float velocity,int tune,float duration){LOCK;m.hit(row,velocity,tune,duration);}
void strike(void *p,int row,float velocity){LOCK;m.hit(row,velocity);}
void transport(void *p,double beat,bool playing){
 LOCK;m.beat=beat;m.playing=playing;m.lead=0;m.clickAge=1;m.settle=true;m.lastClick=int(ceil(beat-1e-6))-1;m.enter();m.seek();m.resetBass();for(auto &o:m.live)o.level=0;for(auto &v:m.voices)v.sample=48000;
}
void strikePan(void *p,int row,float velocity,int tune,float duration,float pan,int lane){LOCK;m.hit(row,velocity,tune,duration,pan,lane);}
void panBass(void *p,unsigned long long token,float pan,int lane){LOCK;for(auto &o:m.live)if(o.key==token){o.lane=lane;o.left=min(1.f,1-pan);o.right=min(1.f,1+pan);}}
void setGates(void *p,const Gate *points,int count){
 vector<Hush> next;
 for(int i=0;i<count;i++){
   if(next.empty()||next.back().lane!=points[i].lane){next.push_back({});next.back().lane=points[i].lane;}
   next.back().points.push_back(points[i]);
 }
 LOCK;
 // An edit while the song plays carries on from the present level.
 for(auto &h:m.hushed){
   auto it=find_if(next.begin(),next.end(),[&](const Hush&n){return n.lane==h.lane;});
   if(it!=next.end()){it->live=h.live;it->now=h.now;}
   else if(h.live<1||h.now<1){next.push_back({});next.back().lane=h.lane;next.back().live=h.live;next.back().now=h.now;}
 }
 m.hushed.swap(next);
 int top=0;for(auto &h:m.hushed)top=max(top,h.lane+1);
 m.heard.assign(top,1.f);
}
void liveGate(void *p,int lane,float gain){LOCK;m.hush(lane).live=gain;}
void setClick(void *p,bool on){LOCK;m.click=on;}
void leadIn(void *p,double beats){LOCK;m.lead=beats;m.counted=-1;}
double leadOf(void *p){LOCK;return m.lead;}
void mixLevels(void *p,float *out){LOCK;for(int i=0;i<2;i++){out[i]=m.peak[i];m.peak[i]=0;}}
double positionOf(void *p){LOCK;return m.beat;}
void mixSpeed(void *p,double speed){LOCK;m.speed=clamp(speed,.0625,1.);}
void loopRange(void *p,double start,double end){LOCK;m.from=start;m.to=end;m.enter();}
void audioBlock(void *p,float *left,float *right,int frames){
 auto &m=*(Mixer*)p; unique_lock<mutex> guard(m.lock,try_to_lock);
 if(!guard){fill_n(left,frames,0);fill_n(right,frames,0);return;}
 const double pace=m.playing?m.speed:1;
 for(int i=0;i<frames;i++){
   float l=0,r=0;
   if(m.playing && m.lead>0){
     // Count-in: the song waits while the clicks go by.
     if(m.counted<0){m.counted=floor(m.lead+.5);m.tock(m.lastClick,true);}
     double before=m.lead;m.lead=max(0.,m.lead-m.step*pace);
     if(m.lead>1e-9 && ceil(before-1e-9)!=ceil(m.lead-1e-9))m.tock(m.lastClick,false);
   }else if(m.playing){
     if(m.loop&&m.inside&&m.beat>=m.to-1e-8)m.repeat(m.beat-m.to);
     if(m.beat>=m.end-1e-8){
       if(m.loop&&m.to>m.from)m.repeat(m.beat-m.end);
       else if(m.loop){m.beat=max(0.,m.beat-m.end);m.next=0;m.cursor=0;m.lastClick=-1;}
       else{m.beat=m.end;m.playing=false;}
     }
     while(m.next<m.events.size() && m.events[m.next].t<=m.beat+1e-8){
       auto &e=m.events[m.next++]; if(m.drums>0)m.hit(e.row,e.v*m.drums,e.tune,e.duration,e.pan,e.lane);
     }
     while(m.cursor<m.bass.size() && m.bass[m.cursor].t<=m.beat+1e-8){
       m.startBass(m.bass[m.cursor++],0);
     }
     double s=m.beat*m.rate/(m.step*hz); size_t k=size_t(s)*2;
     if(k+3<m.pcm.size()){
       float u=s-floor(s);
       l=m.music*(m.pcm[k]*(1-u)+m.pcm[k+2]*u);
       r=m.music*(m.pcm[k+1]*(1-u)+m.pcm[k+3]*u);
     }
     if(m.playing){
       int line=int(floor(m.beat+1e-6));
       if(m.click && line>m.lastClick)m.tock(line,line%4==0);
       m.beat+=m.step*pace;
     }
   }
   if(!m.hushed.empty())m.follow();
   for(auto &v:m.voices)if(v.sample<24000){
     int k=int(v.sample);
     float a=m.bank[v.row][k],b=k+1<24000?m.bank[v.row][k+1]:0;
     float x=(a+(b-a)*float(v.sample-k))*v.gain*m.share(v.lane);
     v.sample+=v.speed*pace;v.gain*=pace==1||v.decay==1?v.decay:powf(v.decay,float(pace));
     l+=x*(v.row==2?.74f:1)*v.left;r+=x*(v.row==1?.88f:1)*v.right;
   }
   float sub=0,other=0;
   if(m.playing&&!m.bass.empty())for(auto &o:m.synth)if(o.level>0){float s=o.sample(pace/hz)*m.share(o.lane);sub+=s*o.left;other+=s*o.right;}
   if(m.lastLive)for(auto &o:m.live)if(o.level>0){float s=o.sample(pace/hz)*m.share(o.lane);sub+=s*o.left;other+=s*o.right;}
   if(sub!=0||other!=0){
     l+=.59f*tanhf(.82f*sub);r+=.59f*tanhf(.82f*other);
   }
   if(m.clickAge<.09f){
     float s=.30f*sinf(6.283185f*m.clickHz*m.clickAge)*expf(-62*m.clickAge);
     l+=s;r+=s;m.clickAge+=float(1/hz);
   }
   left[i]=clamp(l,-1.f,1.f);right[i]=clamp(r,-1.f,1.f);
   m.peak[0]=max(m.peak[0],fabsf(left[i]));m.peak[1]=max(m.peak[1],fabsf(right[i]));
 }
}
