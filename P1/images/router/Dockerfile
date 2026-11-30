# ===========================================================================
#  BADASS - image 2 : the router / VTEP  ("routeur_<login>-N")
#
#  Subject requires, in a single image:
#    * a packet routing manager (zebra or quagga)      -> FRRouting's zebra
#    * the service BGPD active and configured          -> frr bgpd  (+ EVPN)
#    * the service OSPFD active and configured         -> frr ospfd
#    * an IS-IS routing engine service                 -> frr isisd
#    * busybox or an equivalent                        -> alpine = busybox
#
#  FRR is the maintained successor of Quagga (same vtysh/zebra lineage) and is
#  the only one of the two that speaks BGP EVPN (RFC 7432), which part 3 needs.
#
#  Subject: "No IP address should be configured by default."
#  -> /etc/frr/frr.conf is left empty in the image.  Each node is configured
#     from its console with the commented file committed in P1/ P2/ P3.
# ===========================================================================
FROM alpine:3.20

LABEL org.opencontainers.image.title="badass-router" \
      org.opencontainers.image.description="FRR (zebra/bgpd/ospfd/isisd) VTEP for GNS3"

RUN apk add --no-cache \
        frr \
        busybox-extras \
        iproute2 \
        iputils \
        bridge-utils \
        tcpdump \
 && ln -sf /bin/busybox /usr/bin/busybox

# Which routing engines this image runs.  The subject asks for bgpd, ospfd and
# an IS-IS engine to be active; zebra is the RIB/kernel dataplane manager that
# all of them talk to.  frr-start reads this very file to decide what to spawn.
COPY daemons      /etc/frr/daemons
COPY vtysh.conf   /etc/frr/vtysh.conf
COPY frr-start    /usr/local/bin/frr-start

RUN chmod +x /usr/local/bin/frr-start \
 && install -d -o frr -g frr -m 0755 /var/run/frr /var/log/frr \
 && : > /etc/frr/frr.conf \
 && chown frr:frr /etc/frr/daemons /etc/frr/vtysh.conf /etc/frr/frr.conf \
 && chmod 0640 /etc/frr/frr.conf

# Boot: the routing daemons come up active (with an empty configuration),
# then GNS3's console gets an interactive shell.
CMD ["/bin/sh", "-c", "frr-start; exec /bin/sh"]
