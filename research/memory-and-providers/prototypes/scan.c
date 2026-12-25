// clang -O3 -std=c11 scan.c -o "$scratch/scan" && "$scratch/scan"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#ifdef __ARM_NEON
#include <arm_neon.h>
#endif
enum { D=256, K=10, N=31 };
static uint32_t state=42;
static int8_t next(void) {
    state=1664525u*state+1013904223u;
    return (state>>24)-128;
}
static int dot(const int8_t *a, const int8_t *b) {
#ifdef __ARM_NEON
    int32x4_t sum=vdupq_n_s32(0);
    for(int j=0;j<D;j+=16){
        int8x16_t u=vld1q_s8(a+j), v=vld1q_s8(b+j);
        sum=vpadalq_s16(sum,vmull_s8(vget_low_s8(u),vget_low_s8(v)));
        sum=vpadalq_s16(sum,vmull_high_s8(u,v));
    }
    return vaddvq_s32(sum);
#else
    int sum=0;
    for(int j=0;j<D;j++)sum+=a[j]*b[j];
    return sum;
#endif
}
static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC,&t);
    return 1000.*t.tv_sec + t.tv_nsec*1e-6;
}
static int compare(const void *x,const void *y){
    double a=*(const double*)x,b=*(const double*)y;
    return (a>b)-(a<b);
}
int main(void){
    for(int n=10000;n<=1000000;n*=10){
        int8_t *matrix=malloc((size_t)n*D), query[D];
        if(!matrix)return 1;
        for(int i=0;i<n*D;i++)matrix[i]=next();
        double times[N]; long check=0;
        for(int t=-2;t<N;t++){
            for(int j=0;j<D;j++)query[j]=next();
            int score[K],id[K];
            for(int j=0;j<K;j++){score[j]=INT32_MIN;id[j]=-1;}
            double start=now();
            for(int i=0;i<n;i++){
                int s=dot(matrix+i*D,query);
                if(s<=score[K-1])continue;
                int j=K-1;
                for(;j && score[j-1]<s;j--){score[j]=score[j-1];id[j]=id[j-1];}
                score[j]=s;id[j]=i;
            }
            if(t>=0)times[t]=now()-start;
            for(int j=0;j<K;j++)check+=score[j]+id[j];
        }
        qsort(times,N,sizeof(double),compare);
        printf("%d x %d int8, %d bytes, top10 ms med=%.3f p95=%.3f checksum=%ld\n",
               n,D,n*D,times[N/2],times[29],check);
        free(matrix);
    }
}
