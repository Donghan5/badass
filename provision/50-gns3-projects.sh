#!/bin/bash
# --------------------------------------------------------------------------
# Register the two images as GNS3 templates and drop the ready-made projects
# into ~/GNS3/projects, so GNS3 opens on the part 1 diagram.
#
# Everything here is written ONCE.  Re-provisioning leaves your GNS3 settings
# and your projects alone - GNS3 records the id of the docker container it
# created for each node inside the project file, so silently regenerating one
# would orphan those containers and the next start would fail with a docker
# "name already in use" conflict.
#
#   BADASS_FORCE_PROJECT=1 vagrant provision --provision-with projects
# forces a clean regeneration (and prunes the orphaned containers).
# --------------------------------------------------------------------------
set -euo pipefail

# Defaults describe the Vagrant box; overridable so the script can be run and
# tested outside it.
USER_HOME=${BADASS_USER_HOME:-/home/vagrant}
GNS3_USER=${BADASS_GNS3_USER:-vagrant}
GNS3_HOME=${BADASS_GNS3_HOME:-$USER_HOME/GNS3}
CFG=${BADASS_GNS3_CFG:-$USER_HOME/.config/GNS3/2.2}
FORCE=${BADASS_FORCE_PROJECT:-0}

PARTS="P1 P2 P2-multicast P3"

mkdir -p "$GNS3_HOME/images" "$CFG" "$USER_HOME/.config/autostart"

write_once() {           # write_once <file> <generator...>
    local f=$1; shift
    if [ -f "$f" ] && [ "$FORCE" != "1" ]; then
        echo "    keeping existing $(basename "$f")"
        return
    fi
    "$@" > "$f"
    echo "    wrote $(basename "$f")"
}

# A project file names the docker container of every node it owns.  Rewriting
# any project orphans those containers, and the next start then collides on
# the container names - so prune once, before the first project is rewritten,
# for every project rather than just for P1.
PRUNED=0
prune_gns3_containers() {
    [ "$PRUNED" -eq 0 ] || return 0
    PRUNED=1
    local ids
    ids=$(docker ps -aq --filter "name=GNS3." 2>/dev/null || true)
    if [ -n "$ids" ]; then
        # shellcheck disable=SC2086
        docker rm -f $ids >/dev/null 2>&1 || true
        echo "    pruned $(echo "$ids" | wc -l) orphaned GNS3 container(s)"
    fi
}

write_project() {        # write_project <part>
    local part=$1 file
    file="$GNS3_HOME/projects/$part/$part.gns3"
    mkdir -p "$GNS3_HOME/projects/$part"
    if [ -f "$file" ] && [ "$FORCE" != "1" ]; then
        echo "    keeping existing $part.gns3"
        return
    fi
    prune_gns3_containers
    python3 /badass/tools/gns3gen.py project "$part" > "$file"
    echo "    wrote $part.gns3"
}

echo "==> GNS3 gui settings (skip the setup wizard)"
write_once "$CFG/gns3_gui.conf"        python3 /badass/tools/gns3gen.py gui-config

echo "==> GNS3 templates: badass host / badass router"
write_once "$CFG/gns3_controller.conf" python3 /badass/tools/gns3gen.py templates

echo "==> GNS3 projects: $PARTS"
for part in $PARTS; do
    write_project "$part"
done

echo "==> autostart GNS3 on the desktop"
# GNS3 opens on P1, the part the evaluation starts from.
PROJ="$GNS3_HOME/projects/P1/P1.gns3"
cat > "$USER_HOME/.config/autostart/gns3.desktop" <<DK
[Desktop Entry]
Type=Application
Name=GNS3
Comment=BADASS lab - opens the P1 project
Exec=gns3 $PROJ
Terminal=false
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=5
DK

if id -u "$GNS3_USER" >/dev/null 2>&1; then
    chown -R "$GNS3_USER:$GNS3_USER" "$USER_HOME/.config" "$GNS3_HOME"
fi

echo "==> GNS3 projects ready"
