/* SPDX-License-Identifier: MIT */
/* Neutral load generator: replays request bytes from a file and compares every reply with the expected bytes.
   load HOST PORT unary CONNS SECONDS REQ THREADS WANT       each call is a new TCP connection
   load HOST PORT bidi  CONNS SECONDS START THREADS MSG WANT  CONNS open calls, one MSG out and one WANT back, repeated
   Prints: calls calls/s p50us p99us errors calls-with-warmup */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <poll.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
static struct sockaddr_in A; static int BIDI; static double SECS;
static unsigned char *REQ,*WANT,*MSG,*HELLO; static int nREQ,nWANT,nMSG,nHELLO;
static uint64_t now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1000000000ull+t.tv_nsec;}
static unsigned char*rd(const char*p,int*n){FILE*f=fopen(p,"rb");if(!f){perror(p);exit(1);}unsigned char*b=malloc(1<<20);*n=fread(b,1,1<<20,f);fclose(f);return b;}
typedef struct{int fd,got,phase,want;uint64_t t0;unsigned char*buf;}C;
typedef struct{int id,conns;uint64_t ops,err,all;uint32_t*h;}T;
#define HN 400000 /* 0.25 us buckets to 100 ms */
static void opn(int ep,C*c,T*t){static __thread unsigned rr;
 int one=1;c->fd=socket(AF_INET,SOCK_STREAM|SOCK_NONBLOCK,0);
 struct sockaddr_in s={.sin_family=AF_INET};s.sin_addr.s_addr=htonl(0x7f000002+t->id*50+(rr++%50));
 setsockopt(c->fd,IPPROTO_IP,24,&one,4);bind(c->fd,(void*)&s,sizeof s);
 setsockopt(c->fd,6,TCP_NODELAY,&one,4);c->t0=now();c->got=0;
 connect(c->fd,(void*)&A,sizeof A);
 /* loopback connect finishes at once; the request goes out on the same trip */
 int sent=send(c->fd,REQ,nREQ,MSG_NOSIGNAL);
 /* on a busy machine the connect can finish a little later: wait for it, inside the timed call, and send once more */
 if(sent<0&&(errno==EAGAIN||errno==ENOTCONN)){struct pollfd w={c->fd,POLLOUT,0};if(poll(&w,1,1000)==1)sent=send(c->fd,REQ,nREQ,MSG_NOSIGNAL);}
 if(sent!=nREQ){t->err++;}
 struct epoll_event e={EPOLLIN,{.ptr=c}};epoll_ctl(ep,EPOLL_CTL_ADD,c->fd,&e);
 c->phase=1;c->want=BIDI?nHELLO:nWANT;if(BIDI&&send(c->fd,MSG,nMSG,MSG_NOSIGNAL)!=nMSG)t->err++;}
static void*run(void*a){T*t=a;int ep=epoll_create1(0);C*cs=calloc(t->conns,sizeof(C));
 for(int i=0;i<t->conns;i++){cs[i].buf=malloc(nWANT+nHELLO+256);opn(ep,&cs[i],t);}
 uint64_t warm=now()+200000000ull,end=warm+(uint64_t)(SECS*1e9);struct epoll_event ev[256];
 for(;;){int n=epoll_wait(ep,ev,256,100);uint64_t tn=now();if(tn>end)break;
  for(int k=0;k<n;k++){C*c=ev[k].data.ptr;int r=recv(c->fd,c->buf+c->got,c->want-c->got,0);
   if(r<=0){if(r<0&&errno==EAGAIN)continue;t->err++;close(c->fd);opn(ep,c,t);continue;}
   c->got+=r;if(c->got<c->want)continue;
   const unsigned char*w=BIDI?HELLO:WANT;
   if(memcmp(c->buf,w,c->want)){t->err++;close(c->fd);opn(ep,c,t);continue;}
   uint64_t te=now();if(!BIDI||c->phase)t->all++;
   if((!BIDI||c->phase)&&te>warm){t->ops++;uint64_t b=(te-c->t0)/250;t->h[b<HN?b:HN-1]++;}
   if(BIDI){c->got=0;c->want=nHELLO;c->t0=te;if(send(c->fd,MSG,nMSG,MSG_NOSIGNAL)!=nMSG)t->err++;}
   else{close(c->fd);opn(ep,c,t);}
  }}
 return 0;}
int main(int c,char**v){A.sin_family=AF_INET;inet_pton(AF_INET,v[1],&A.sin_addr);A.sin_port=htons(atoi(v[2]));
 BIDI=!strcmp(v[3],"bidi");int conns=atoi(v[4]);SECS=atof(v[5]);int th=atoi(v[7]);if(th>conns)th=conns;
 REQ=rd(v[6],&nREQ);if(BIDI){MSG=rd(v[8],&nMSG);HELLO=rd(v[9],&nHELLO);}else{WANT=rd(v[8],&nWANT);}
 T t[16]={0};pthread_t p[16];for(int i=0;i<th;i++){t[i].id=i;t[i].conns=conns/th;t[i].h=calloc(HN,4);pthread_create(&p[i],0,run,&t[i]);}
 uint64_t ops=0,err=0,all=0;for(int i=0;i<th;i++){pthread_join(p[i],0);ops+=t[i].ops;all+=t[i].all;err+=t[i].err;}
 uint64_t s=0;double p50=0,p99=0;for(int k=0;k<HN;k++){for(int i=0;i<th;i++)s+=t[i].h[k];if(!p50&&s*2>=ops)p50=k*.25;if(!p99&&s*100>=ops*99){p99=k*.25;break;}}
 printf("%lu %.0f %.1f %.1f %lu %lu\n",ops,ops/SECS,p50,p99,err,all);return 0;}
