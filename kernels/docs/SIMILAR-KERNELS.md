# Kernels like the owner's (MDM9650, 3.18.31), web research 2026-12-22

## Qualcomm source (read from git.codelinaro.org, clo/la/kernel/msm-3.18)
- 57 files that differ between Netgear's sources RDQAS and 12.06.03 (without sound/ and other parts left out of our stored diff) were compared with all 9x50 tags in the clone: `kernels/data/caf-tags.txt` (date, tag, files/hunks equal to 12.06.03, to RDQAS, to 12.05.05.00).
- Nearest: LE.BR.1.3.1-10710-9x50 (2018-09-07), 54 of 57 files. The other 3: arch/arm/include/sierra_smem.h (not in the Qualcomm tree) and two defconfigs.
- RDQAS: nearest 06110/06310 (May 2017), 54 of 57.
- 10710 -> 16810 (2022-05-12), same branch, still SUBLEVEL 31: 211 files (`kernels/data/caf-10710-16810.files`). None defines a checked function; netdevice.h, skbuff.h, module.h, net/rmnet_data, net/core/dev.c, skbuff.c, net/ipv4, net/packet, arch/arm code and the arm defconfigs unchanged. kernel/futex.c, net/ipv6/route.c, net/core/sockev_nlmcast.c, ipa (nat, rt, flt, utils, rm, 3 lines of ipa_v3/ipa_i.h) and net/wireless changed.
- The other branch, LE.UM.1.3*, changes dev.c, skbuff.c, netdevice.h, skbuff.h, rmnet_data; the seven tags looked at show SUBLEVEL 48/66/71 there, so `uname -r` tells the branches apart.
- NOT proven: that Netgear built 12.06.08/11/21/39 from this branch, and that Netgear changed nothing itself.

## Descriptor framework and rmnet_perf (read, ideas for r10 only)
- rmnet_descriptor.c merges what the modem hardware already coalesced and checked (MAPv5 header, error bit per packet); a packet with a checksum error is cut out of the group. MDM9650's 3.18 rmnet_data has no MAPv5, so this part does not carry over.
- Header after merging: IP checksum new, TCP checksum = pseudo header, CHECKSUM_PARTIAL, gso_size/gso_segs/gso_type set. IPv4 options or IPv6 extension headers: not merged.
- rmnet_perf_tcp_opt.c: next sequence number must match, options byte for byte equal, same payload length, at most 50 packets and a size limit per flow; SYN/FIN/RST/URG/CWR/PSH or an empty ACK: first the held flow goes up, then napi_gro_flush, then the packet itself, then napi_gro_flush again. Out of order: flow first, then the packet. This is the order to compare `mg` with.

## Seen only in search results (pages not opened)
- 12.05.05.12: users saw build date 2019/11/26. GitHub jla3378/MR1100-Kernel: `3.18.31 #1 PREEMPT Tue Nov 26 17:24:37 PST 2019`. Probably the same firmware. Repository not opened by me: attaching it was refused. Correction by the owner: the source in that repository is Netgear's published 12.05.05.00 source, so it says nothing about the kernel of Nov 2019; only its config.gz might come from that router.
- 4PDA: a post with the owner's exact kernel line (Fri Oct 12 12:15:16 PDT 2018).
- Build dates: 12.06.11.00 and 12.05.05.14 2020/01/24, 12.06.21.00 2021/01/08, 12.06.39.00 2021/05/10. 12.06.08.00: owner says 2019/10/16, not confirmed by me.
- ZTE MF286D modem: 3.18.31 #1 PREEMPT Fri Nov 27 11:53:02 CST 2020, another one from July 2023. Sierra EM7565: mdm9650-perf 3.18.31, 2019-06-28. No kernel source of theirs found.
- Nobody found with a similar acceleration on MDM9650.

## Netgear source
- GPL page read 2026-12-22: contact opensource@netgear.com; MR1100 archives linked: V12.05.05.00 and MR1100-1EEEUS-MR1. archive.org netgearfirmwaresgpl: newest 9X50 archive is 12.06.04.00.
- Asking the server for other archive names proves nothing: it answers 404 to this client even for the linked file.
- MR2100 uses NTGX24, MR5100 NTGX55: other chips.
