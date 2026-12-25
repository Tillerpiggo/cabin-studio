#pragma once
#include <stdbool.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct { int r; float t,d,peak,w; } E;
typedef struct { float drive, gap, red,green,blue; } Style;
typedef struct { double t; int row; float v; int tune; float duration,pan; int lane; } Note;
typedef struct {double t,d; float frequency,level; int patch; float pan; int lane;} BassNote;
// How much of a track is heard from beat t on, in a straight line to the next.
typedef struct {double t; float gain; int lane;} Gate;
void setBass(void *p,const BassNote *notes,int count);
// Replace the notes of some lanes and keep the rest. `notes` holds one list
// after the other, each in time order.
void setLanes(void *p,const int *lanes,const int *counts,int lists,const BassNote *notes);
void keyBass(void *p,unsigned long long token,float frequency,float level,float duration,int patch);
void bassSpectrum(const float *pcm,int frames,double rate,float *out,int ticks);
double detectTempo(const float *pcm,int frames,double rate,double *strength);
void rush(unsigned char *pixels,int size,int stride,const E *events,int count,float time,const Style *style,bool score);
void renderSolo(bool on);
bool renderingSolo(void);
void drawn(bool ok);
bool drawFailed(void);
void eachBand(int count,void (^body)(size_t));
void shrink4(const unsigned char *src,int stride,int n,unsigned char *dst,int dstStride);
void addGlow4(unsigned char *dst,int stride,int n,const unsigned char *small,int smallStride,double amount);
void spinStage(const unsigned char *src,int stride,unsigned char *dst,int dstStride,int n,double angle,double zoom);
void *newMixer(void);
void freeMixer(void *p);
void updateMix(void *p,const Note *notes,int count,double bpm,double length,bool loop,float backing,float kit);
void strikePan(void *p,int row,float velocity,int tune,float duration,float pan,int lane);
void panBass(void *p,unsigned long long token,float pan,int lane);
// Mute effects. The points are sorted by lane and beat and follow the song.
// The live gate follows the player and works while the song is stopped.
void setGates(void *p,const Gate *points,int count);
void liveGate(void *p,int lane,float gain);
void setClick(void *p,bool on);
void leadIn(void *p,double beats);
double leadOf(void *p);
void mixLevels(void *p,float *out);
void soundtrack(void *p,const float *samples,int frames,double rate);
void strikeTuned(void *p,int row,float velocity,int tune,float duration);
void strike(void *p,int row,float velocity);
void transport(void *p,double beat,bool playing);
double positionOf(void *p);
// Repeat beats [start,end) while looping. An empty range repeats the whole song.
void loopRange(void *p,double start,double end);
void audioBlock(void *p,float *left,float *right,int frames);
#ifdef __cplusplus
}
#endif
