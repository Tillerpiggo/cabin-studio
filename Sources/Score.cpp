// Regenerate the Eventide 96 BPM loop with clang++ -O3 -std=c++17
// Sources/Score.cpp -o build/score && build/score > Resources/Eventide.wav
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdint>
using namespace std;
constexpr int rate=48000,frames=rate*20;
constexpr double beat=.625,tau=6.283185307;
double dry[2][frames],space[2][frames],master[2][frames];
void add(int ch,int t,double value){dry[ch][(t+frames)%frames]+=value;}
void voice(int key,double at,int type,double level,double pan){
    double hz=440*exp2((key-69)/12.);
    for(int i=0;i<rate*6;i++){
        double t=i/double(rate),x=tau*t*hz,y=0;
        if(type==0){ // sub with a softly opening filter
            y=(sin(x+.52*sin(x)*exp(-t*3))+.18*sin(2*x)+.082*sin(3*x))*(1-exp(-t*14))*exp(-t*.46)*clamp((2.5-t)*7,0.,1.);
        } else if(type==1){ // slow beating strings
            double env=(1-exp(-t*1.75))*exp(-t*.34)*clamp((4.2-t)*.8,0.,1.);
            y=env*(sin(x*1.0031+.26*sin(2*x))+.7*sin(x*.996)+.51*sin(2*x+.31*sin(t*6))+.21*sin(x*3.002)+.073*sin(5*x));
        } else { // glass keys
            y=(sin(x+1.33*exp(-t*5)*sin(2.006*x))+.43*sin(x*.998)+.29*exp(-t*3)*sin(x*3.99)+.13*sin(2*x))*exp(-t*1.94)*(1-exp(-t*260));
        }
        int j=round(at*beat*rate)+i;
        add(0,j,level*y*sqrt(1-pan));
        add(1,j+int(23*abs(pan)),level*y*sqrt(1+pan));
    }
}
int main(int argc,char **){
    int chords[8][5]={{38,50,53,57,64},{34,50,53,57,60},{29,48,53,57,64},{36,48,55,58,62},
                      {34,50,53,57,60},{38,50,53,57,64},{36,48,52,55,60},{34,46,53,57,60}};
    int melody[]={62,69,72,77,65,69,60,55,62,72,69,65,64,60,57,53};
    for(int i=0;i<8;i++){
        auto c=chords[i];
        voice(c[0],4*i,0,.165,0);
        for(int j=1;j<5;j++) voice(c[j],i*4-.21+.062*j,1,.033,(j%2==0?.61:-.61));
        if(argc==1)for(int j=0;j<2;j++){
            int note=melody[2*i+j];
            double at=4*i+j*2.75;
            voice(note,at,2,.117,(note-63)/36.);
            voice(note+12,at+.013,2,.024,(63-note)/21.);
        }
        if(i>=3&&i!=7)for(int j=0;j<4;j++) voice(c[j+1]+12,4*i+j+.5,2,.036,.4*cos(1.31*j));
    }
    // Stereo, circular delay and damped parallel combs with wraparound tails.
    for(int c=0;c<2;c++){
        for(int i=0;i<frames;i++){
            double echo=0;
            for(int j=1;j<=5;j++) echo+=dry[(c+j)%2][(i+frames-22500*j)%frames]*pow(.387,j);
            master[c][i]=dry[c][i]+echo*.63;
        }
    }
    for(int c=0;c<2;c++) for(int k:{1777,2221,2833,3329,3923,4127,4787,5723}){
        double memory[6400]={},lp=0;
        int d=k+c*173;
        for(int i=0;i<frames*2;i++){
            double old=memory[i%d];
            lp+=.38*(old-lp);
            memory[i%d]=master[c][i%frames]+lp*.87;
            if(i>=frames)space[c][i-frames]+=.066*old;
        }
    }
    auto w=[](unsigned x,int n){for(int i=0;i<n;i++)putchar((x>>(i*8))&255);};
    printf("RIFF");w(36+4*frames,4);printf("WAVEfmt ");w(16,4);w(1,2);w(2,2);
    w(rate,4);w(rate*4,4);w(4,2);w(16,2);printf("data");w(frames*4,4);
    for(int i=0;i<frames;i++)for(int c=0;c<2;c++){
        double gain=1-.32*exp(-double(i%120000)/5900);
        double v=.74*tanh(1.77*gain*(master[c][i]+space[c][i]));
        w(int16_t(v*32767),2);
    }
}
