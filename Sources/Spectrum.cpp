#include "Bridge.h"
#include <algorithm>
#include <array>
#include <complex>
#include <vector>
#include <cmath>

namespace {
using C=std::complex<float>;
constexpr int N=256, window=160, fs=1200;
constexpr float pi=3.14159265359f;
float ramp(float a,float b,float f){
    float x=std::clamp((f-a)/(b-a),0.f,1.f);
    return x*x*(3-2*x);
}
}
// Hann STFT at 120 Hz. Keep independent stereo energies, including out-of-phase
// subs. A cascaded anti-alias filter precedes conversion to the analysis rate.
void bassSpectrum(const float *pcm,int frames,double rate,float *out,int ticks){
    if(!pcm||frames<1||rate<=0)return;
    std::array<C,N> twiddle;
    float win[window];
    for(int i=0;i<N;i++)twiddle[i]=std::polar(1.f,-2*pi*i/N);
    for(int i=0;i<window;i++)win[i]=.5f-.5f*cosf(2*pi*i/window);
    struct Stereo{float l=0,r=0;};
    std::vector<Stereo> samples(ticks*10+window);
    // Three Butterworth sections, 335 Hz corner. Transposed direct form II.
    struct Section {
        float b,a1,a2,x=0,y=0;
        float step(float v){
            float z=b*v+x;x=2*b*v-a1*z+y;y=b*v-a2*z;return z;
        }
    } filter[2][3];
    float k=tanf(pi*std::min(.38,335/rate));
    for(auto &side:filter)for(int i=0;i<3;i++){
        float d=2*k*cosf((2*i+1)*pi/12),norm=1/(1+d+k*k);
        side[i]={k*k*norm,2*(k*k-1)*norm,(1-d+k*k)*norm};
    }
    int j=0;
    for(int i=0;i<frames;i++){
        float l=pcm[2*i],r=pcm[2*i+1];
        for(int h=0;h<3;h++){l=filter[0][h].step(l);r=filter[1][h].step(r);}
        while(j<ticks*10 && i>=int(j*rate/fs))samples[(j++)+window/2]={l,r};
    }
    float phase[3]={},env[3]={},frequency[3]={31,67,137};
    for(int tick=0;tick<ticks;tick++){
        // Pack L + iR into one complex Fourier transform. Summing mirrored
        // bin energies cancels cross terms before the band split.
        C a[N]={};
        for(int i=0;i<window;i++){
            auto s=samples[tick*10+i];a[i]=C(s.l,s.r)*win[i];
        }
        for(int i=1,b=0;i<N;i++){
            int mask=N/2;while(b&mask){b^=mask;mask>>=1;}b^=mask;
            if(i<b)std::swap(a[i],a[b]);
        }
        for(int h=1;h<N;h*=2)for(int i=0;i<N;i+=h*2)for(int m=0;m<h;m++){
            C x=a[i+m],y=a[i+m+h]*twiddle[m*N/(2*h)];
            a[i+m]=x+y;a[i+m+h]=x-y;
        }
        float power[3]={},moment[3]={};
        for(int i=2;i<52;i++){
            float hz=float(i*fs)/N;
            float s=ramp(33,54,hz),h=ramp(80,109,hz);
            float w[]={1-s,s-h,h};
            float energy=(std::norm(a[i])+std::norm(a[N-i]))*ramp(12,23,hz)*(1-ramp(198,235,hz));
            for(int z=0;z<3;z++) {power[z]+=energy*w[z];moment[z]+=energy*hz*w[z];}
        }
        for(int z=0;z<3;z++){
            float level=sqrtf(power[z]/(N*window*.375f));
            level=std::max(0.f,level-.0045f);
            env[z]+=(level-env[z])*(level>env[z]?.72f:.095f);
            if(level>.003f)frequency[z]+=(moment[z]/power[z]-frequency[z])*(env[z]<.01?1:.33);
            phase[z]+=2*pi*(1.0f+frequency[z]*.044f)/120;
            if(phase[z]>2*pi)phase[z]-=2*pi;
            float *v=out+tick*9+3*z;
            v[0]=env[z];v[1]=frequency[z];v[2]=phase[z];
        }
    }
}
