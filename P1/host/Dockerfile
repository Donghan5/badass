# Image 1 - the end device (host_pzinurov-N in every part).
#
# The subject asks for "a system of your choice" containing "at least busybox
# or an equivalent". Alpine is built on busybox: sh, ip, ping, ifconfig... are
# all busybox applets, so the plain Alpine image already fits.
#
# No IP address is configured here: each host gets its address from its own
# file in P2/ or P3/, once it is placed in a topology.
FROM alpine:3.22
CMD ["/bin/sh"]
