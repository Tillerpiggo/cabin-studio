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
// Lighter versions of a model. Lighten.cpp says what the numbers mean.
void lighten(const float *at,int poses,const float *paint,int corners,const unsigned *faces,int count,const int *goals,int versions,unsigned *out,float *errors);
// Where a model breaks, and how every triangle flies. In Shards.cpp.
void shards(const float *at,int corners,const unsigned *faces,const int *ends,int versions,float size,float *out);
// What is so thin that it has to be kept as wide as a pixel, also there.
void strands(const float *at,int corners,const unsigned *faces,int count,float *out);
double detectTempo(const float *pcm,int frames,double rate,double *strength);
// Painting the window, in Brush.cpp. A sketch is a list of steps, and `brush`
// puts the ones that touch `job` into pixels. Rows count from the top.
typedef struct {int x0,y0,x1,y1;} Cut;
// A clip in 1/256 of a pixel. It is soft when an edge runs through pixels.
typedef struct {Cut edge; bool soft;} Crop;
enum {stepBox,stepShape,stepDecal,stepNotes};
typedef struct {
  int kind,crop; Cut area; unsigned int dye;
  Cut box;                              // a box: its edges in 1/256 of a pixel
  const void *data; int w,h,midX,midY;  // a stamp: its size, and the column and row that repeat
  double scale,tx,ty;                   // notes: from points to pixels
} Step;
// One lane of notes as columns, and where its beats and pitches are.
typedef struct {
  int count; const double *begin,*length,*end,*first,*last; const int *pitch;
  const unsigned int *dyes; const unsigned char *marked;  // a color for each note, and which are selected
  unsigned int dye,mark; double from,to,start,scale,dx,gap,least,middle,unit,rise,high,corner; int sum;
} NoteRow;
Cut edges(double left,double top,double right,double bottom);
void brush(unsigned char *pixels,int stride,const Step *steps,int first,int count,const Crop *crops,Cut job);
// Notes to and from the text of a project file, in NoteFile.cpp. `has` is 1
// with a calibration and 2 with a feel. All return -1 for anything unusual.
typedef struct {unsigned char id[16]; long pitch; double start,length,velocity,hit[4],feel; int has;} FileNote;
typedef struct {long track,begin,end;} NoteSpan;
long noteSpans(const char *text,long size,NoteSpan *out,long room);
long readNotes(const char *text,long size,FileNote *out,long room);
long writeNotes(const FileNote *notes,long count,const char *const *samples,char *out,long room);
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
// How fast the song plays, up to 1. A mixer of its own, as in an export, plays at 1.
void mixSpeed(void *p,double speed);
// Repeat beats [start,end) while looping. An empty range repeats the whole song.
void loopRange(void *p,double start,double end);
void audioBlock(void *p,float *left,float *right,int frames);
#ifdef __cplusplus
}
#endif
