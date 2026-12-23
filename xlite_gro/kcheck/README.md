# Kernel check (kcheck)

Taken from branch `xlite-gro-kernels` (commit 646d07f, used there by the r9kc module). `xlite_gro_kcheck.h` is unchanged.
Instead of one kernel's build date and addresses, the module checks at load that the code and options it depends on are the same.

- `funcs.txt`: the 128 functions of r9kc plus `dev_queue_xmit_nit.constprop.27`, the only reader of `packet_type.id_match` and
  `.af_packet_priv` in the receive/transmit core; r10 fills in both. `packet_setsockopt` also shows them, but `af_packet.c` differs in 12.05.05.
- `fields.txt`, `fields.py`: which function shows the place of which struct field. Six `rmnet_data` fields were added for r10.
- `table.sh`: makes `xlite_gro_kc.h` from a kernel image. `gen_kc.py`: one include path changed, otherwise as in 646d07f.
- `mkprecheck.sh`: makes `precheck.sh`, to be run before insmod. The module's own check runs only after the kernel has used `struct module`.
