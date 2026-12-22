#ifndef MOCK_H
#define MOCK_H
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <errno.h>
#include <stddef.h>
#include <time.h>
#undef offsetof
#define offsetof __builtin_offsetof
#include <arpa/inet.h>
typedef uint8_t u8,__u8; typedef uint16_t u16,__be16,__sum16; typedef uint32_t u32,__be32,__wsum; typedef uint64_t u64; typedef int32_t s32; typedef int64_t s64;
#define __init
#define __force
#define HZ 100
#define PAGE_SIZE 4096
extern unsigned long jiffies; extern u64 now_ns;
#define time_after(a,b) ((long)((b)-(a))<0)
#define msecs_to_jiffies(m) ((unsigned long)(m)/10)
#define jiffies_to_msecs(j) ((unsigned)((j)*10))
#define unlikely(x) (x)
#define likely(x) (x)
#define module_param(n,t,p)
#define module_param_named(a,b,c,d)
#define module_param_cb(a,b,c,d)
#define MODULE_PARM_DESC(a,b)
#define MODULE_LICENSE(x)
#define MODULE_DESCRIPTION(x)
#define module_init(f) int mod_init(void){return f();}
struct kernel_param{int x;}; struct kernel_param_ops{int(*set)(const char*,const struct kernel_param*);int(*get)(char*,const struct kernel_param*);};
#define pr_err(...) printf(__VA_ARGS__)
#define pr_warn(...) printf(__VA_ARGS__)
#define pr_warn_ratelimited(...) do{ if(verbose) printf(__VA_ARGS__);}while(0)
#define pr_info(...) do{ if(verbose) printf(__VA_ARGS__);}while(0)
extern int verbose;
#define scnprintf(b,s,...) snprintf(b,s,__VA_ARGS__)
static inline int kstrtoint(const char*s,int b,int*r){*r=(int)strtol(s,0,b);return 0;}
#define GFP_ATOMIC 1
#define GFP_KERNEL 2
#define kzalloc(n,f) calloc(1,n)
#define kfree(p) free(p)
/* ---- skb */
struct net_device; struct napi_struct;
enum{CHECKSUM_NONE,CHECKSUM_UNNECESSARY,CHECKSUM_COMPLETE,CHECKSUM_PARTIAL};
typedef struct{int counter;}atomic_t;
#define atomic_read(a) ((a)->counter)
struct page{int refs,order;unsigned char*mem;struct page*lnk;};
typedef struct{struct{struct page*p;}page;u16 page_offset,size;}skb_frag_t;
#define MAX_SKB_FRAGS 17
struct skb_shared_info{int nr_frags;unsigned short gso_size,gso_segs,gso_type;skb_frag_t frags[MAX_SKB_FRAGS];};
struct sk_buff{struct sk_buff*next,*prev;struct net_device*dev;unsigned char*data,*head;unsigned len,data_len,truesize,cap;u8 ip_summed,pkt_type;__be16 protocol;unsigned head_frag:1;char cb[48] __attribute__((aligned(8)));int cloned;atomic_t users;
 u16 csum_start,csum_offset;u64 born;struct sk_buff*chain,*tail;unsigned glen;int segs;struct skb_shared_info sh;};
#define skb_shinfo(s) (&(s)->sh)
#define PACKET_OUTGOING 4
#define SKB_GSO_TCPV4 1
#define skb_frag_size_add(f,n) ((f)->size=(u16)((f)->size+(n)))
static inline bool skb_can_coalesce(struct sk_buff*s,int i,const struct page*p,int off){if(!i)return false;skb_frag_t*f=&s->sh.frags[i-1];return p==f->page.p&&off==f->page_offset+f->size;}
static inline void skb_fill_page_desc(struct sk_buff*s,int i,struct page*p,int off,int n){if(i>=MAX_SKB_FRAGS){printf("FAIL: too many frags\n");exit(1);}s->sh.frags[i].page.p=p;s->sh.frags[i].page_offset=(u16)off;s->sh.frags[i].size=(u16)n;s->sh.nr_frags=i+1;}
struct sk_buff*alloc_skb(unsigned,int);
static inline void skb_reserve(struct sk_buff*s,int n){s->data+=n;}
static inline unsigned char*__skb_put(struct sk_buff*s,unsigned n){unsigned char*p=s->data+s->len;if(p+n>s->head+s->cap){printf("FAIL: skb_over_panic\n");exit(1);}s->len+=n;return p;}
static inline unsigned char*__skb_pull(struct sk_buff*s,unsigned n){if(n>s->len){printf("FAIL: pull\n");exit(1);}s->len-=n;return s->data+=n;}
#define skb_reset_mac_header(s)
#define skb_reset_network_header(s)
#define skb_set_transport_header(s,n)
#define __GFP_COMP 0
#define __GFP_NOWARN 0
#define __GFP_NORETRY 0
struct page*alloc_pages(int,unsigned);
#define alloc_page(f) alloc_pages(f,0)
void put_page(struct page*);
#define get_page(p) ((p)->refs++)
#define page_address(p) ((void*)(p)->mem)
#define ALIGN(x,a) (((x)+(a)-1)&~((a)-1))
#define min(a,b) ((a)<(b)?(a):(b))
#define rcu_dereference(x) (x)
#define ETH_P_ALL 3
#define cpu_to_be16(x) ((uint16_t)((((x)&0xff)<<8)|((x)>>8)))
#define ETH_P_MAP 0xDA1A
struct sk_buff_head{struct sk_buff*next,*prev;unsigned qlen;};
static inline void __skb_queue_head_init(struct sk_buff_head*q){q->next=q->prev=(struct sk_buff*)q;q->qlen=0;}
static inline void __skb_queue_tail(struct sk_buff_head*q,struct sk_buff*s){s->next=(struct sk_buff*)q;s->prev=q->prev;q->prev->next=s;q->prev=s;q->qlen++;}
static inline struct sk_buff*__skb_dequeue(struct sk_buff_head*q){struct sk_buff*s=q->next;if(s==(struct sk_buff*)q)return NULL;q->next=s->next;s->next->prev=(struct sk_buff*)q;q->qlen--;s->next=s->prev=NULL;return s;}
#define skb_queue_empty(q) ((q)->next==(struct sk_buff*)(q))
#define skb_queue_len(q) ((q)->qlen)
#define pskb_may_pull(s,n) ((s)->len>=(n))
#define skb_shared(s) ((s)->users.counter>1)
#define skb_cloned(s) ((s)->cloned)
static inline int skb_unclone(struct sk_buff*s,int f){(void)f;s->cloned=0;return 0;}
void kfree_skb(struct sk_buff*);
#define ETH_P_IP 0x0800
#define IP_DF 0x4000
#define IP_MF 0x2000
#define IP_OFFSET 0x1FFF
#undef IPPROTO_TCP
#define IPPROTO_TCP 6
struct iphdr{u8 ihl:4,version:4;u8 tos;__be16 tot_len,id,frag_off;u8 ttl,protocol;__sum16 check;__be32 saddr,daddr;};
struct tcphdr{__be16 source,dest;__be32 seq,ack_seq;u16 res1:4,doff:4,fin:1,syn:1,rst:1,psh:1,ack:1,urg:1,ece:1,cwr:1;__be16 window;__sum16 check;__be16 urg_ptr;};
#define get_unaligned(p) ({ __typeof__(*(p)) _v; memcpy((void*)&_v,(p),sizeof _v); _v; })
static inline void csum_replace2(__sum16*c,__be16 o,__be16 n){u32 s=(u16)~*c+(u16)~o+n;s=(s&0xffff)+(s>>16);s+=s>>16;*c=(__sum16)~s;}
static inline u32 csum_partial(const void*p,int n,u32 s){const u8*b=p;u64 t=s;int i;for(i=0;i+1<n;i+=2){u16 w;memcpy(&w,b+i,2);t+=w;}if(n&1)t+=b[n-1];while(t>>32)t=(t&0xffffffff)+(t>>32);return(u32)t;}
static inline u16 csum_fold(u32 s){s=(s&0xffff)+(s>>16);s+=s>>16;return(u16)~s;}
static inline u32 csum_partial_copy_nocheck(const void*a,void*b,int n,u32 s){memcpy(b,a,(size_t)n);return csum_partial(b,n,s);}
static inline u16 ip_fast_csum(const u8*p,int n){return csum_fold(csum_partial(p,n*4,0));}
static inline u16 csum_tcpudp_magic(u32 a,u32 b,unsigned len,u8 pr,u32 s){u64 t=(u64)s+a+b+htonl(((u32)pr<<16)|len);while(t>>32)t=(t&0xffffffff)+(t>>32);return csum_fold((u32)t);}
static inline u32 jhash_3words(u32 a,u32 b,u32 c,u32 i){u32 h=a*0x9e3779b1u^(b+i)*0x85ebca6bu^c*0xc2b2ae35u;h^=h>>15;h*=0x27d4eb2f;h^=h>>13;return h;}
/* ---- net_device */
typedef enum{RX_HANDLER_CONSUMED,RX_HANDLER_ANOTHER,RX_HANDLER_EXACT,RX_HANDLER_PASS} rx_handler_result_t; typedef rx_handler_result_t rx_handler_func_t(struct sk_buff**);
typedef int netdev_tx_t;
#define NETDEV_TX_OK 0
struct net_device_ops{netdev_tx_t(*ndo_start_xmit)(struct sk_buff*,struct net_device*);};
struct net{int x;}; extern struct net init_net;
struct net_device{char name[16];rx_handler_func_t*rx_handler;void*rx_handler_data;struct{u64 rx_packets,rx_bytes;}stats;const struct net_device_ops*netdev_ops;int type,hard_header_len,addr_len,mtu,flags,tx_queue_len;u64 features,hw_features,wanted_features;int refs;};
#define NETIF_F_GRO 1
#define ARPHRD_NONE 0xFFFE
#define IFF_NOARP 0x80
#define NET_NAME_UNKNOWN 0
#define dev_net(d) (&init_net)
#define net_eq(a,b) ((a)==(b))
#define dev_hold(d) ((d)->refs++)
#define dev_put(d) ((d)->refs--)
#define ASSERT_RTNL()
/* rtnl is a plain mutex: taking it twice deadlocks. In 3.18.31 nf_unregister_hook() ends in
 * nf_queue_nf_hook_drop(), which takes rtnl_lock(): calling it with rtnl held hung the QEMU guest (r10.1). */
static int mock_rtnl;
static inline void mock_rtnl_lock(void){if(mock_rtnl){fprintf(stderr,"MOCK: rtnl_lock() while rtnl is held (deadlock)\n");abort();}mock_rtnl=1;}
#define rtnl_lock() mock_rtnl_lock()
#define rtnl_unlock() (mock_rtnl=0)
#define synchronize_net()
int netdev_rx_handler_register(struct net_device*,rx_handler_func_t*,void*); void netdev_rx_handler_unregister(struct net_device*);
struct sock;struct packet_type{__be16 type;struct net_device*dev;int(*func)(struct sk_buff*,struct net_device*,struct packet_type*,struct net_device*);bool(*id_match)(struct packet_type*,struct sock*);void*af_packet_priv;};extern struct packet_type*the_pt;
#define dev_add_pack(p) (the_pt=(p))
#define dev_remove_pack(p) (the_pt=NULL)
int netif_receive_skb(struct sk_buff*);
struct net_device*alloc_netdev(int,const char*,int,void(*)(struct net_device*));
#define register_netdev(d) 0
#define unregister_netdev(d)
#define free_netdev(d) free(d)
struct net_device*__dev_get_by_name(struct net*,const char*);
struct notifier_block{int(*notifier_call)(struct notifier_block*,unsigned long,void*);}; extern struct notifier_block*the_nb;
#define register_netdevice_notifier(n) (the_nb=(n),0)
#define NOTIFY_DONE 0
#define NETDEV_REGISTER 5
#define NETDEV_UNREGISTER 6
#define NETDEV_GOING_DOWN 9
#define NETDEV_CHANGENAME 10
#define netdev_notifier_info_to_dev(p) ((struct net_device*)(p))
/* ---- netfilter */
#define NF_ACCEPT 1
#define NF_STOLEN 2
#define NFPROTO_IPV4 2
#define NF_INET_PRE_ROUTING 0
#ifndef INT_MIN
#define INT_MIN (-2147483647-1)
#endif
#define THIS_MODULE 0
struct nf_hook_ops{unsigned int(*hook)(const struct nf_hook_ops*,struct sk_buff*,const struct net_device*,const struct net_device*,int(*)(struct sk_buff*));int owner,pf,hooknum,priority;};extern struct nf_hook_ops*the_hook;
#define nf_register_hook(o) (the_hook=(o),0)
#define nf_unregister_hook(o) do{if(mock_rtnl){fprintf(stderr,"MOCK: nf_unregister_hook() with rtnl held: 3.18.31 nf_queue_nf_hook_drop() takes rtnl_lock() (deadlock)\n");abort();}the_hook=NULL;}while(0)
#define skb_network_header(s) ((s)->data)
/* ---- napi */
struct napi_struct{unsigned long state;int weight;int(*poll)(struct napi_struct*,int);struct sk_buff*gro[8];int ngro;};
#define netif_napi_add(d,n,p,w) ((n)->poll=(p),(n)->weight=(w),(n)->state=1)
#define netif_napi_del(n)
#define napi_enable(n) ((n)->state=0)
void napi_schedule(struct napi_struct*); int napi_gro_receive(struct napi_struct*,struct sk_buff*); void napi_complete(struct napi_struct*); void napi_gro_flush(struct napi_struct*,bool);
void local_bh_disable(void); void local_bh_enable(void);
/* ---- time */
u64 local_clock(void);
typedef struct{s64 tv64;} ktime_t; static inline ktime_t ns_to_ktime(u64 n){ktime_t k={(s64)n};return k;}
enum hrtimer_restart{HRTIMER_NORESTART,HRTIMER_RESTART};
#define CLOCK_MONOTONIC 1
#define HRTIMER_MODE_REL 1
struct hrtimer{enum hrtimer_restart(*function)(struct hrtimer*);u64 exp;int act;}; extern struct hrtimer*hrs[4];extern int nhrs;
#define hrtimer_init(t,c,m) (hrs[nhrs++]=(t),(t)->act=0)
int hrtimer_start(struct hrtimer*,ktime_t,int); int hrtimer_cancel(struct hrtimer*);
struct timer_list{void(*fn)(unsigned long);unsigned long exp;int act;}; extern struct timer_list*the_tm;
#define setup_timer(t,f,d) (the_tm=(t),(t)->fn=(f),(t)->act=0)
#define mod_timer(t,e) ((t)->exp=(e),(t)->act=1)
#define del_timer(t) ((t)->act=0)
struct uts{struct{char release[8],version[8];}name;}; extern struct uts init_uts_ns;
rx_handler_result_t rmnet_rx_handler(struct sk_buff**);
#define kallsyms_lookup_name(n) ((unsigned long)rmnet_rx_handler)
#endif
