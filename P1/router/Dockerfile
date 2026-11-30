# Image 2 - the router (routeur_pzinurov in P1, the VTEPs of P2 and P3).
#
# Based on the official FRRouting image: Alpine (so busybox is there), with
# frrinit.sh starting watchfrr, which launches every daemon enabled in
# /etc/frr/daemons and restarts it if it dies. zebra - the packet routing
# manager the subject asks for - is always started.
FROM quay.io/frrouting/frr:10.5.5

# Enable the three routing engines the subject requires: BGP, OSPF and IS-IS.
# (one integrated /etc/frr/frr.conf for all daemons, so "write memory" works)
RUN sed -i -e 's/^bgpd=no/bgpd=yes/' \
           -e 's/^ospfd=no/ospfd=yes/' \
           -e 's/^isisd=no/isisd=yes/' /etc/frr/daemons \
 && echo 'service integrated-vtysh-config' > /etc/frr/vtysh.conf

# tcpdump, to watch the VXLAN traffic from inside a router in P2/P3
RUN apk add --no-cache tcpdump

# No IP address is configured: frr.conf is empty. Each router gets its
# addresses and routing setup from its own file in P2/ or P3/.

# Start the routing daemons in the background, then hand over to a shell.
# GNS3's "Console" is attached to the container's main process: the image's
# own default (watchfrr in the foreground) would leave a console that ignores
# everything you type. With a shell as the main process, a router's console
# behaves like a host's.
CMD ["sh", "-c", "/usr/lib/frr/frrinit.sh start >/dev/null && exec sh"]
