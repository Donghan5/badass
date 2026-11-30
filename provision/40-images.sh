#!/bin/bash
# --------------------------------------------------------------------------
# Build the two docker images the subject asks for.  Each image is built from
# its own directory: no node configuration is baked in.
# --------------------------------------------------------------------------
set -euo pipefail
cd /badass

echo "==> building badass/host:latest   (alpine = busybox)"
docker build -q -t badass/host:latest   P1/images/host

echo "==> building badass/router:latest  (alpine + FRR zebra/bgpd/ospfd/isisd)"
docker build -q -t badass/router:latest P1/images/router

docker images | grep -E 'REPOSITORY|badass/'
echo "==> images done"
