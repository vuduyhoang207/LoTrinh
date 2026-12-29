#include "App/Rules.h"
#include <assert.h>
#include <stdio.h>
int main(void){
 assert(ahead(0,100,359,0,0,5,30)==100);
 assert(ahead(0,100,180,0,0,5,30)<0);
 assert(ahead(25,100,0,0,0,5,30)<0);
 assert(ahead(0,-15,0,0,20,5,30)==0);
 assert(ahead(0,-21,0,0,20,5,30)<0);
 assert(ahead(0,10,0,0,0,21,30)<0);
 assert(ahead(0,300,0,0,0,5,90)==300);
 assert(ahead(0,300,0,0,0,5,30)<0);
 assert(ahead(0,5,-1,0,0,5,30)<0);
 assert(!overspeed(60,60,3,0));
 assert(!overspeed(61,60,1,0));
 assert(overspeed(61,60,2,0));
 assert(overspeed(59,60,0,1));
 assert(!overspeed(58,60,0,1));
 assert(!overspeed(80,0,3,0));
 assert(!due(604799) && due(604800) && due(-1));
 puts("16 checks passed");
}
