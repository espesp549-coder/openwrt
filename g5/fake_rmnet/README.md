# fake_rmnet (test only)

A stand-in for the device's rmnet driver, so that xlite_gro r10 (`mg=1`) can be tested in QEMU. It is never built for the device.

- `fmodem0` (moved into ns `srv`): the server sends here. Each packet becomes a MAP frame (4-byte header, padding, optional 8-byte checksum trailer). Frames are packed into one kmalloc'd buffer of up to 14 KB, flushed after 16 packets or 1 ms, and passed to `netif_rx` on `rmnet_ipa0` with protocol `ETH_P_MAP`.
- `rmnet_ipa0`: the rx_handler is `rmnet_rx_handler`. Its `rx_handler_data` is `struct rmnet_phys_ep_conf_s`, generated at build time from the `XG_RMNET_BEGIN`..`XG_RMNET_END` copy in `xlite_gro.c`. It deaggregates like `net/rmnet_data`: one alloc and one copy per frame. If the trailer is valid and the sum matches, the frame is passed as `CHECKSUM_UNNECESSARY`. If it is valid and the sum doesn't match, the frame is freed (as rmnet does). If the valid bit is clear, it's passed as `CHECKSUM_NONE`.
- `rmnet_data0`: carries the test traffic. Its uplink goes straight to `fmodem0`.
- Parameters: `ck` (0 no trailer, 1 valid, 2 valid bit clear), `loss_ppm`, `dup_ppm`, `reorder_ppm`, `corrupt_ppm`, `present` (0/1 removes or adds `rmnet_ipa0` and `rmnet_data0`), plus `fr_*` counters.
