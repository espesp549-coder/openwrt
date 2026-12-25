/* net off IF...: tso gso sg tx-csum gro rx-csum off, like `ethtool -K`.  net veth A B: a veth pair (busybox ip cannot name the peer)
 * net load FILE: one finit_module call (busybox insmod tries a refused module a second time with init_module, which gives a second log line) */
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/syscall.h>
#include <linux/ethtool.h>
#include <linux/sockios.h>
#include <linux/rtnetlink.h>
#include <linux/veth.h>
static char b[1024]; static struct nlmsghdr *h = (void *)b;
static struct rtattr *put(int t, const void *d, int n) { struct rtattr *a = (void *)(b + NLMSG_ALIGN(h->nlmsg_len)); a->rta_type = t; a->rta_len = RTA_LENGTH(n); if (n) memcpy(RTA_DATA(a), d, n); h->nlmsg_len = NLMSG_ALIGN(h->nlmsg_len) + RTA_ALIGN(a->rta_len); return a; }
static void end(struct rtattr *a) { a->rta_len = b + h->nlmsg_len - (char *)a; }
int main(int c, char **v)
{
	int s, i, j, bad = 0; unsigned k[] = { ETHTOOL_STSO, ETHTOOL_SGSO, ETHTOOL_SSG, ETHTOOL_STXCSUM, ETHTOOL_SGRO, ETHTOOL_SRXCSUM };
	if (c == 3 && !strcmp(v[1], "load")) { if (syscall(SYS_finit_module, open(v[2], O_RDONLY), "", 0)) { printf("load: errno %d\n", errno); return 1; } return 0; }
	if (c == 4 && !strcmp(v[1], "veth")) {
		struct rtattr *l, *d, *p; struct { struct nlmsghdr h; struct nlmsgerr e; } r; struct ifinfomsg im; memset(&im, 0, sizeof im); s = socket(AF_NETLINK, SOCK_RAW, NETLINK_ROUTE);
		h->nlmsg_len = NLMSG_LENGTH(sizeof(im)); h->nlmsg_type = RTM_NEWLINK; h->nlmsg_flags = NLM_F_REQUEST | NLM_F_CREATE | NLM_F_EXCL | NLM_F_ACK;
		put(IFLA_IFNAME, v[2], strlen(v[2]) + 1); l = put(IFLA_LINKINFO, 0, 0); put(IFLA_INFO_KIND, "veth", 5); d = put(IFLA_INFO_DATA, 0, 0); p = put(VETH_INFO_PEER, &im, sizeof im); put(IFLA_IFNAME, v[3], strlen(v[3]) + 1); end(p); end(d); end(l);
		send(s, b, h->nlmsg_len, 0); recv(s, &r, sizeof r, 0); if (r.e.error) printf("veth: error %d\n", r.e.error); return !!r.e.error;
	}
	s = socket(AF_INET, SOCK_DGRAM, 0);
	for (i = 2; i < c; i++) for (j = 0; j < 6; j++) { struct ethtool_value e = { k[j], 0 }; struct ifreq r; memset(&r, 0, sizeof r); strncpy(r.ifr_name, v[i], 15); r.ifr_data = (void *)&e; if (ioctl(s, SIOCETHTOOL, &r)) { printf("off %s %d: failed\n", v[i], j); bad = 1; } }
	return bad;
}
