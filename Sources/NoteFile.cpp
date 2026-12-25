// Notes to and from the text of a project file. A large song is nearly all
// notes, and they have one simple form, so they are read and written here on
// several cores while Foundation does the rest (ProjectFile.swift). Anything
// that looks unusual is refused, and then Foundation does all of it.
#include "Bridge.h"
#include <charconv>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <xlocale.h>
namespace {
struct Text {
 const char *p,*end;
 bool next(char c){if(p<end&&*p==c){p++;return true;}return false;}
 bool next(const char *s,size_t n){if(size_t(end-p)>=n&&memcmp(p,s,n)==0){p+=n;return true;}return false;}
 void space(){while(p<end&&(*p==' '||*p=='\n'||*p=='\r'||*p=='\t'))p++;}
 // What stands between two quotes. Escapes are stepped over, not resolved.
 bool quoted(const char *&from,size_t &n){
   if(!next('"'))return false;
   from=p;
   while(p<end&&*p!='"')p+=*p=='\\'?2:1;
   if(p>=end)return false;
   n=p++-from;return true;
 }
 // Steps over one value of any kind.
 bool skip(){
   int depth=0;const char *s;size_t n;
   do{
     space();
     if(p>=end)return false;
     char c=*p;
     if(c=='"'){if(!quoted(s,n))return false;}
     else if(c=='{'||c=='['){depth++;p++;continue;}
     else if(c=='}'||c==']'){if(!depth)return false;depth--;p++;}
     else if(c==','||c==':'){if(!depth)return false;p++;continue;}
     else{
       const char *from=p;
       while(p<end&&*p!=','&&*p!=':'&&*p!='}'&&*p!=']'&&*p>' ')p++;
       if(p==from)return false;
     }
   }while(depth);
   return true;
 }
};
// Calls `each` with every key of an object. It must step over the value.
template<class F>bool object(Text &t,F each){
 t.space();
 if(!t.next('{'))return false;
 t.space();
 if(t.next('}'))return true;
 for(;;){
   const char *key;size_t n;
   t.space();
   if(!t.quoted(key,n))return false;
   t.space();
   if(!t.next(':'))return false;
   t.space();
   if(!each(key,n))return false;
   t.space();
   if(t.next('}'))return true;
   if(!t.next(','))return false;
 }
}
bool is(const char *key,size_t n,const char *name){return n==strlen(name)&&memcmp(key,name,n)==0;}

const double tens[]={1e0,1e1,1e2,1e3,1e4,1e5,1e6,1e7,1e8,1e9,1e10,1e11,1e12,1e13,1e14,1e15,1e16,1e17,1e18,1e19,1e20,1e21,1e22};
// A number as `strtod` reads it. Both are exact when the digits fit 53 bits
// and the power of ten is small. The others go to `strtod` itself.
bool number(Text &t,double &out,bool whole=false){
 const char *from=t.p;
 bool minus=t.next('-');
 unsigned long long m=0;int digits=0,point=0,power=0;
 auto digit=[&]{return t.p<t.end&&*t.p>='0'&&*t.p<='9';};
 if(!digit())return false;
 if(*t.p=='0'){t.p++;if(digit())return false;}
 else while(digit()){m=m*10+(*t.p++-'0');digits++;}
 if(!whole){
   if(t.next('.')){
     if(!digit())return false;
     while(digit()){m=m*10+(*t.p++-'0');if(m)digits++;point++;}
   }
   if(t.p<t.end&&(*t.p=='e'||*t.p=='E')){
     t.p++;
     bool less=t.next('-');if(!less)t.next('+');
     if(!digit())return false;
     while(digit()&&power<9999)power=power*10+(*t.p++-'0');
     if(digit())return false;
     if(less)power=-power;
   }
 }
 power-=point;
 if(digits<=19&&m<=(1ull<<53)&&power>=-22&&power<=22){
   double v=double(m);
   v=power<0?v/tens[-power]:v*tens[power];
   out=minus?-v:v;return true;
 }
 if(whole)return false;
 char copy[64];size_t n=t.p-from;
 if(n>=sizeof copy)return false;
 memcpy(copy,from,n);copy[n]=0;
 out=strtod_l(copy,nullptr,nullptr);
 return std::isfinite(out);
}
int nibble(char c){return c>='0'&&c<='9'?c-'0':c>='A'&&c<='F'?c-'A'+10:c>='a'&&c<='f'?c-'a'+10:-1;}
bool identity(Text &t,unsigned char *id){
 if(t.end-t.p<38||t.p[0]!='"'||t.p[37]!='"')return false;
 const char *s=t.p+1;
 if(s[8]!='-'||s[13]!='-'||s[18]!='-'||s[23]!='-')return false;
 int bad=0;
 for(int i=0,at=0;i<16;i++,at+=2){
   if(at==8||at==13||at==18||at==23)at++;
   int a=nibble(s[at]),b=nibble(s[at+1]);bad|=a|b;id[i]=a<<4|(b&15);
 }
 t.p+=38;return bad>=0;
}
bool note(Text &t,FileNote &n){
 int seen=0;
 n.has=0;
 if(!t.next('{'))return false;
 do{
   const char *key;size_t k;double v;int bit;
   if(!t.quoted(key,k)||!t.next(':'))return false;
   if(is(key,k,"id")){bit=1;if(!identity(t,n.id))return false;}
   else if(is(key,k,"pitch")){bit=2;if(!number(t,v,true))return false;n.pitch=long(v);}
   else if(is(key,k,"start")){bit=4;if(!number(t,n.start))return false;}
   else if(is(key,k,"duration")){bit=8;if(!number(t,n.length))return false;}
   else if(is(key,k,"velocity")){bit=16;if(!number(t,n.velocity))return false;}
   else if(is(key,k,"feel")){bit=32;n.has|=2;if(!number(t,n.feel))return false;}
   else if(is(key,k,"calibration")){
     bit=64;n.has|=1;
     int parts=0;
     if(!t.next('{'))return false;
     do{
       if(!t.quoted(key,k)||!t.next(':'))return false;
       int i=is(key,k,"v")?0:is(key,k,"originalD")?1:is(key,k,"peak")?2:is(key,k,"weight")?3:-1;
       if(i<0||parts>>i&1||!number(t,n.hit[i]))return false;
       parts|=1<<i;
     }while(t.next(','));
     if(!t.next('}')||parts!=15)return false;
   }else return false;
   if(seen&bit)return false;
   seen|=bit;
 }while(t.next(','));
 return t.next('}')&&(seen&31)==31;
}

char *put(char *out,double v){
 if(!std::isfinite(v))return nullptr;
 double size=fabs(v);
 if(size>=9007199254740992.)return nullptr;
 if(size==floor(size)){
   if(std::signbit(v))*out++='-';
   return std::to_chars(out,out+32,(unsigned long long)size).ptr;
 }
 // Swift prints the shortest digits that read back the same, like this does,
 // and turns to powers of ten at the same place.
 return std::to_chars(out,out+40,v,size<1e-4?std::chars_format::scientific:std::chars_format::fixed).ptr;
}
char *put(char *out,const unsigned char *id){
 static const char hex[]="0123456789ABCDEF";
 *out++='"';
 for(int i=0;i<16;i++){
   if(i==4||i==6||i==8||i==10)*out++='-';
   *out++=hex[id[i]>>4];*out++=hex[id[i]&15];
 }
 *out++='"';return out;
}
}
// Finds tracks[i].midi.notes for every i. An array ends at the first closing
// bracket, since notes contain none.
long noteSpans(const char *text,long size,NoteSpan *out,long room){
 Text t{text,text+size};
 long found=0;bool once=false;
 bool fine=object(t,[&](const char *key,size_t n){
   if(!is(key,n,"tracks"))return t.skip();
   if(once||!t.next('['))return false;
   once=true;t.space();
   if(t.next(']'))return true;
   for(long track=0;;track++){
     bool midi=false;
     if(!object(t,[&](const char *key,size_t n){
       if(!is(key,n,"midi"))return t.skip();
       if(midi)return false;
       midi=true;
       if(t.p<t.end&&*t.p!='{')return t.skip();
       bool notes=false;
       return object(t,[&](const char *key,size_t n){
         if(!is(key,n,"notes"))return t.skip();
         if(notes||found>=room||t.p>=t.end||*t.p!='[')return false;
         notes=true;
         const char *stop=(const char*)memchr(t.p,']',t.end-t.p);
         if(!stop)return false;
         out[found++]={track,t.p-text+1,stop-text};
         t.p=stop+1;return true;
       });
     }))return false;
     t.space();
     if(t.next(']'))return true;
     if(!t.next(','))return false;
   }
 });
 t.space();
 return fine&&t.p==t.end?found:-1;
}
long readNotes(const char *text,long size,FileNote *out,long room){
 Text t{text,text+size};
 long n=0;
 do{if(n>=room||!note(t,out[n]))return -1;n++;}while(t.next(','));
 return t.p==t.end?n:-1;
}
// Each sample is a note as Foundation writes it, with the values 1 to 9 for
// its numbers. So the order of the keys and all between them come from there.
long writeNotes(const FileNote *notes,long count,const char *const *samples,char *out,long room){
 struct Piece{const char *text;int n;int field;};
 Piece forms[4][12];int parts[4];
 for(int k=0;k<4;k++){
   const char *s=samples[k],*from=s;parts[k]=0;
   while(*s){
     int field=-1;const char *after=s;
     if(s[0]==':'&&s[1]>='1'&&s[1]<='9'){field=s[1]-'0';after=s+2;}
     else if(s[0]==':'&&s[1]=='"'){field=0;after=s+39;}
     if(field<0){s++;continue;}
     if(parts[k]==11)return -1;
     forms[k][parts[k]++]={from,int(s+1-from),field};
     from=s=after;
   }
   forms[k][parts[k]++]={from,int(s-from),-1};
 }
 char *p=out,*end=out+room;
 for(long i=0;i<count;i++){
   const FileNote &n=notes[i];
   if(end-p<700)return -1;
   if(i)*p++=',';
   for(int j=0;j<parts[n.has];j++){
     const Piece &a=forms[n.has][j];
     memcpy(p,a.text,a.n);p+=a.n;
     switch(a.field){
       case 0:p=put(p,n.id);break;
       case 1:p=std::to_chars(p,p+24,n.pitch).ptr;break;
       case 2:p=put(p,n.start);break;
       case 3:p=put(p,n.length);break;
       case 4:p=put(p,n.velocity);break;
       case 5:case 6:case 7:case 8:p=put(p,n.hit[a.field-5]);break;
       case 9:p=put(p,n.feel);break;
     }
     if(!p)return -1;
   }
 }
 return p-out;
}
