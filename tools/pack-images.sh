#!/bin/sh
# ---------------------------------------------------------------------------
# Add the two docker images to a portable project exported from the GNS3 GUI.
#
#   sh tools/pack-images.sh P1/P1.gns3project [P2/P2.gns3project ...]
#
# GNS3 2.2 "Export portable project" never packs Docker images, even with
# "Include base images" ticked, but the subject wants the base images in the
# ZIP.  This appends a `docker save` archive and a restore script to it.
#
# On another machine:  unzip -o X.gns3project load-images.sh docker-images/ \
#                      && sh load-images.sh   then  File > Import portable project
# ---------------------------------------------------------------------------
set -eu
[ $# -ge 1 ] || { echo "usage: $0 <exported.gns3project>..." >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/docker-images"

docker save -o "$work/docker-images/images.tar" badass/host:latest badass/router:latest

cat > "$work/load-images.sh" <<'SH'
#!/bin/sh
set -eu
cd "$(dirname "$0")"
docker load -i docker-images/images.tar
SH
chmod +x "$work/load-images.sh"

for project in "$@"; do
    project=$(realpath "$project")
    (cd "$work" && zip -q -r "$project" load-images.sh docker-images)
    echo "packed images into $project"
done
