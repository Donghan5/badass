#!/bin/sh
# Open GNS3 in the VM's window - what "make up" runs.
#
# GNS3 opens straight on P3, the finished lab (no project dialog). Open a
# project and its nodes start and configure themselves. Other parts:
# File > Open project.
#
#   gns3-open.sh            open the existing projects; build P1, P2,
#                           P2-multicast and P3 only if one of them is missing
#   gns3-open.sh --rebuild  rebuild all four from the node files first
#                           ("make rebuild" - after editing a node file)

profile="--profile ready" dir=$HOME/GNS3/ready port=3081
project=$dir/P3/P3.gns3

rebuild=
[ "$1" = --rebuild ] && rebuild=1

if ps -eo args= | grep -q '[g]ns3-gui/bin/python /usr/bin/gns3'; then
    if [ -n "$rebuild" ]; then
        echo "GNS3 is open in the VM's window: quit it (File > Quit), then run this again."
        exit 1
    fi
    echo "GNS3 is already open in the VM's window."
    exit 0
fi

# With no GNS3 open there should be no node containers. One that is left was
# made by a GNS3 killed with a project open (VM switched off, window closed),
# and would make that project fail to open: "409 Conflict ... already in use".
docker ps -aq --filter name=GNS3. | xargs -r docker rm -f >/dev/null

if [ -n "$rebuild" ]; then
    python3 /badass/scripts/ready.py || exit 1               # fresh from the node files
else
    python3 /badass/scripts/ready.py --if-missing || exit 1  # only if one is missing
fi

# right after boot the desktop takes a few seconds to log in
i=0
until session=$(pgrep -u "$(id -u)" -x xfce4-session); do
    i=$((i + 1))
    [ $i -gt 120 ] && { echo "the VM's desktop did not come up"; exit 1; }
    sleep 1
done
# Both times GNS3 hung or died while starting, the desktop had logged in only
# seconds before. Give it 20 s to settle.
age=$(ps -o etimes= -p "$session" | tr -d ' ')
[ "$age" -lt 20 ] && sleep $((20 - age))

# start GNS3 inside the desktop session, detached from this terminal; its own
# output goes to a log, so if it ever fails to start we can see why
export DISPLAY=:0 XAUTHORITY="$HOME/.Xauthority" XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
log=$HOME/.cache/gns3-open.log
mkdir -p "$(dirname "$log")"
: > "$log"

# start GNS3 and wait until it is really up: the window's process alive and
# its server answering. Returns 1 if it died on the way, 2 if it hung.
start_gns3() {
    echo "--- $(date +%T): gns3 $profile $project" >> "$log"
    setsid gns3 $profile "$project" </dev/null >>"$log" 2>&1 &
    for i in $(seq 60); do
        sleep 1
        alive=$(ps -eo args= | grep -c '[g]ns3-gui/bin/python /usr/bin/gns3')
        [ "$alive" = 0 ] && return 1
        ss -ltn | grep -q ":$port " && return 0
    done
    return 2
}

# Once, right after a boot, GNS3 died while starting and the cause was lost.
# So a start that dies gets one more try; a hang is never retried, so that
# two GNS3 windows can not end up open.
start_gns3; rc=$?
if [ $rc = 1 ]; then
    echo "GNS3 exited while starting - trying once more."
    start_gns3; rc=$?
fi
if [ $rc != 0 ]; then
    echo "GNS3 did not start. Its output ($log in the VM):"
    tail -8 "$log" | sed 's/^/    /'
    exit 1
fi

echo "GNS3 is open in the VM's window, on P3 (give OSPF and BGP a few seconds)."
echo "Other parts: File > Open project > P1, P2 or P2-multicast."
