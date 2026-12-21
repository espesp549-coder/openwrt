xlite_gro r6 probe kit (probe_only: counts only, never diverts).
1. Copy xlite_gro.ko and probe.sh to /tmp on the router (RAM only).
2. Run: sh /tmp/probe.sh   (it checks the kernel and the .ko sha256 first, then deletes the .ko)
3. During the 120 s window, run a speed test over the SIM connection (download from a LAN client).
4. Send back the summary and /tmp/xg_probe.log. If the router rebooted during the probe, say so (/tmp, and the marker in it, do not survive a reboot).
5. Never run rmmod -f; the module stays loaded with enabled=0 until the next reboot.
