#include "Rules.h"
#include <math.h>
double ahead(double e,double n,double c,double b,double len,double acc,double speed){
    if(!(acc>=0 && acc<=20 && c>=0 && c<360 && fabs(remainder(c-b,360))<=35)) return -1;
    double a=b*0.0174532925199433;
    double d=e*sin(a)+n*cos(a), side=e*cos(a)-n*sin(a);
    if(fabs(side)>18 || d < -len || d>fmin(600,fmax(120,speed/3.6*15))) return -1;
    return fmax(0,d);
}
int overspeed(double v,double limit,double seconds,int active){
    if(limit<=0 || v<0) return 0;
    return active ? v>limit-2 : v>limit && seconds>=2;
}
int due(double age){return age<0 || age>=604800;}
