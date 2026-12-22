#include "mock.h"
unsigned long jiffies; u64 now_ns; int verbose; struct net init_net; struct notifier_block*the_nb; struct hrtimer*hrs[4];int nhrs;struct nf_hook_ops*the_hook; struct timer_list*the_tm; struct uts init_uts_ns; struct packet_type*the_pt;
#define XG_FP_FILE "fp_mock.h"
#include "../xlite_gro.c"
u64 local_clock(void){return 0;} int hrtimer_start(struct hrtimer*t,ktime_t k,int m){return 0;} int hrtimer_cancel(struct hrtimer*t){return 0;} void napi_schedule(struct napi_struct*n){} struct sk_buff*alloc_skb(unsigned n,int f){return 0;} struct page*alloc_pages(int f,unsigned o){return 0;} void put_page(struct page*p){} void kfree_skb(struct sk_buff*s){} int netif_receive_skb(struct sk_buff*s){return 0;} rx_handler_result_t rmnet_rx_handler(struct sk_buff**p){return 0;} void napi_gro_flush(struct napi_struct*n,bool o){} void napi_complete(struct napi_struct*n){} int napi_gro_receive(struct napi_struct*n,struct sk_buff*s){return 0;} void local_bh_disable(void){} void local_bh_enable(void){} int netdev_rx_handler_register(struct net_device*d,rx_handler_func_t*f,void*x){return 0;} void netdev_rx_handler_unregister(struct net_device*d){} struct net_device*alloc_netdev(int s,const char*n,int t,void(*f)(struct net_device*)){return 0;} struct net_device*__dev_get_by_name(struct net*n,const char*x){return 0;}
struct udphdr{__be16 a,b,c;__sum16 check;};
#define LOGD(...)
struct rmnet_map_dl_checksum_trailer_s{unsigned char reserved_h;unsigned char valid:1;unsigned char reserved_l:7;unsigned short checksum_start_offset,checksum_length,checksum_value;};
enum{RMNET_MAP_CHECKSUM_OK,RMNET_MAP_CHECKSUM_VALIDATION_FAILED=2,RMNET_MAP_CHECKSUM_FRAGMENTED_PACKET=8,RMNET_MAP_CHECKSUM_SKIPPED,RMNET_MAP_CHECKSUM_ERR_UNKNOWN_TRANSPORT=7};
#define ip_fast_csum(p,n) ip_fast_csum((const u8*)(p),n)
#include "rm.inc"
#undef ip_fast_csum
int main(){srand(5);long ok=0,diff=0;for(long k=0;k<3000000;k++){u8 p[80]={0},t[8]={0};for(int i=0;i<60;i++)p[i]=(u8)(rand()>>7);p[0]=0x45;p[9]=6;p[6]=0x40;p[7]=0;u16 l=htons(60);memcpy(p+2,&l,2);p[10]=p[11]=0;u16 c=ip_fast_csum(p,5);memcpy(p+10,&c,2);p[36]=p[37]=0;u32 a,b;memcpy(&a,p+12,4);memcpy(&b,p+16,4);c=csum_tcpudp_magic(a,b,40,6,csum_partial(p+20,40,0));if(k%7==0)c=0xffff;if(k%11==0)c=0;memcpy(p+36,&c,2);u16 v=csum_fold(csum_partial(p,60,0));if(k%5==0)v^=(u16)(1<<(k%16));memcpy(t+6,&v,2);t[1]=1;
 int x=rmnet_map_validate_ipv4_packet_checksum(p,(void*)t)==0,y=xg_trailer_ok(t,(void*)p,(void*)(p+20));ok+=x;diff+=x!=y;}printf("checksum rule: %ld accepted, %ld different from rmnet\n",ok,diff);return diff!=0;}
