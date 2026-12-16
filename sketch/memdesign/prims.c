#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec*1e-9;}
#define N 50000000
static volatile unsigned rc_v; static void *volatile sink;
int main(void){
  unsigned rc=1; double t0,t1;
  t0=now(); for(long i=0;i<N;i++){__atomic_fetch_add(&rc,1,__ATOMIC_RELAXED);__atomic_sub_fetch(&rc,1,__ATOMIC_ACQ_REL);} t1=now();
  printf("atomic inc+dec        %6.2f ns\n",(t1-t0)*1e9/N);
  t0=now(); for(long i=0;i<N;i++){rc_v++;rc_v--;} t1=now();
  printf("plain inc+dec         %6.2f ns\n",(t1-t0)*1e9/N);
  long n=N/5;
  t0=now(); for(long i=0;i<n;i++){char*p=malloc(32);p[0]=i;sink=p;free(p);} t1=now();
  printf("malloc+free 32B       %6.2f ns\n",(t1-t0)*1e9/n);
  /* batch: 64 live, then free (like a scope's temps) */
  void*a[64];
  t0=now(); for(long i=0;i<n/64;i++){for(int k=0;k<64;k++){a[k]=malloc(24+k);((char*)a[k])[0]=k;} for(int k=0;k<64;k++)free(a[k]);} t1=now();
  printf("malloc+free batch/64  %6.2f ns per string\n",(t1-t0)*1e9/(n/64*64));
  static char arena[1<<16]; size_t top=0;
  t0=now(); for(long i=0;i<n/64;i++){top=0;for(int k=0;k<64;k++){char*p=arena+top;top+=(24+k+15)&~15;p[0]=k;sink=p;}} t1=now();
  printf("bump alloc + reset    %6.2f ns per string\n",(t1-t0)*1e9/(n/64*64));
  void **reg=malloc(64*sizeof(void*)); size_t len=0;
  t0=now(); for(long i=0;i<n;i++){reg[len++]=(void*)i; if(len==64)len=0;} t1=now();
  printf("registry push         %6.2f ns\n",(t1-t0)*1e9/n);
  return 0;
}
