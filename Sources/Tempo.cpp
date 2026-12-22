#include "Bridge.h"
#include <vector>
#include <algorithm>
#include <cmath>
using namespace std;

// Positive log-energy flux across four bands. Accumulate at 200 Hz so
// short attacks keep a consistent phase at different sample rates.
double detectTempo(const float *pcm,int frames,double rate,double *strength){
    *strength=0;
    if(frames<rate*4) return 0;
    const int hz=200;
    const int count=min(180*hz,int(frames*double(hz)/rate));
    vector<float> env(count);
    double prev[4]={},poles[2][3]={},alpha[3],root=0;
    for(int j=0;j<3;j++)alpha[j]=1-exp(-6.2831853*(j==0?125:j==1?800:4400)/rate);
    for(int i=0;i<count;i++){
        int begin=int(i*rate/hz),end=int((i+1)*rate/hz);
        double band[4]={};
        for(int s=2*begin;s<2*end;s++){
            double x=pcm[s],prior=0;auto z=poles[s%2];
            root+=x*x;
            for(int j=0;j<3;j++){
                z[j]+=alpha[j]*(x-z[j]);
                double val=z[j]-prior;
                band[j]+=val*val;prior=z[j];
            }
            band[3]+=(x-prior)*(x-prior);
        }
        for(int j=0;j<4;j++){
            double a=log1p(120*sqrt(band[j]/(end-begin)));
            env[i]+=max(0.,a-prev[j]);
            prev[j]=a;
        }
    }
    if(sqrt(root/(count*rate/hz*2))<0.0008)return 0;
    vector<float> f(count);
    double energy=0;
    for(int i=3;i<count-4;i++){
        double local=0;
        for(int k=max(0,i-20);k<min(count,i+21);k++)local+=env[k];
        double peak=env[i]+0.6*(env[i-1]+env[i+1])+0.25*(env[i-2]+env[i+2]);
        f[i]=max(0.,peak-3.5*local/41)/(0.8+0.10*local);
        energy+=f[i]*f[i];
    }
    if(energy<1e-5)return 0;
    const int maxLag=min(1250,int(count*0.76));
    vector<double> corr(maxLag+1);
    for(int lag=22;lag<=maxLag;lag++){
        double dot=0;
        for(int i=lag;i<count;i++)dot+=f[i]*f[i-lag];
        corr[lag]=dot/energy;
    }
    auto at=[&](double k){
        if(k>=maxLag||k<22)return 0.;
        int i=int(k);return corr[i]+(corr[i+1]-corr[i])*(k-i);
    };
    double noise=0;
    for(int i=50;i<260;i++)noise+=corr[i]/210.;
    double best=0,bpm=0,confidence=0;
    for(int n=450;n<=2300;n++){
        double b=n/10.,lag=60.*hz/b;
        double periodic=at(lag)+0.68*at(2*lag)+0.37*at(3*lag)+0.37*at(4*lag);
        double score=(periodic+0.21*at(lag/2)+0.11*at(1.5*lag))*
            exp(-0.92*pow(log(b/122),2));
        if(at(lag/2)>0.72)score*=0.62;
        if(score>best){best=score;bpm=b;confidence=periodic/2.42;}
    }
    *strength=confidence;
    return confidence>=max(0.18,noise+0.085) ? bpm:0;
}
