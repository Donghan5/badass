# ===========================================================================
#  BADASS - image 1 : the end device  ("host_<login>-N")
#
#  Subject: "The first image should be based on a system of your choice and
#            must contain at least busybox or an equivalent solution."
#
#  Alpine IS busybox: /bin/sh, ip, ifconfig, ping, arp ... are all busybox
#  applets, so the requirement is met by construction.  busybox-extras is
#  added on top for telnet/telnetd (GNS3 consoles a node over telnet).
#
#  Subject: "No IP address should be configured by default."
#  -> nothing here touches the network.  The image carries no node
#     configuration either: each node is configured from its console with
#     the commented file committed in P1/ P2/ P3.
# ===========================================================================
FROM alpine:3.20

LABEL org.opencontainers.image.title="badass-host" \
      org.opencontainers.image.description="busybox/alpine end device for GNS3"

RUN apk add --no-cache \
        busybox-extras \
        iproute2 \
        iputils \
        tcpdump \
 && ln -sf /bin/busybox /usr/bin/busybox

# GNS3 consoles the node and expects an interactive shell to be there.
CMD ["/bin/sh"]
