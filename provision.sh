#!/bin/bash
# Run by "vagrant up"; safe to run again with "vagrant provision".
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
APT="apt-get -y -qq -o Dpkg::Options::=--force-confold"
HOME_DIR=/home/vagrant
GNS3_CFG=$HOME_DIR/.config/GNS3/2.2

# a package server briefly down (Launchpad answering 503) must not fail the
# build: apt tries each download up to 10 times
echo 'Acquire::Retries "10";' > /etc/apt/apt.conf.d/80-badass-retries

# When an index still fails after those retries, plain "apt-get update" only
# prints "W: Failed to fetch ... 503" and exits 0, and the install after it
# dies with "Unable to locate package". --error-on=any turns that warning into
# a failure, and the whole update is tried again after a pause.
apt_update() {
    local try
    for try in 1 2 3 4 5; do
        apt-get update -qq --error-on=any && return 0
        [ "$try" = 5 ] && break
        echo "apt-get update failed (try $try of 5), retrying in $((try * 20))s..." >&2
        sleep $((try * 20))
    done
    echo "apt-get update failed 5 times: the apt output above says which source;" \
         "if it is a 503, run 'vagrant provision' again later" >&2
    return 1
}
# refresh once, and only before something is installed: re-running provision
# on a finished VM then never contacts the package servers, so an outage
# cannot stop it
APT_FRESH=0
apt_ready() {
    [ "$APT_FRESH" = 1 ] || apt_update
    APT_FRESH=1
}
# installed PKG...: every package fully installed. "dpkg -s" also succeeds for
# a package removed with its config files left, or half installed.
installed() {
    local pkg
    for pkg in "$@"; do
        [ "$(dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null)" = installed ] \
            || return 1
    done
}

# a run stopped in the middle of an install leaves dpkg waiting for this; if
# a package still lacks a dependency, apt fetches it
dpkg --configure -a || { apt_ready; $APT -f install; }

BASE_PKGS="ca-certificates curl gnupg lsb-release software-properties-common make unzip"
if ! installed $BASE_PKGS; then
    apt_ready
    $APT install --no-install-recommends $BASE_PKGS
fi

echo "==> 1. kernel modules"
printf 'vxlan\nbridge\n' > /etc/modules-load.d/badass.conf
modprobe vxlan
modprobe bridge

echo "==> 2. docker"
if ! command -v docker >/dev/null; then
    install -m0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
        | gpg --batch --yes --dearmor -o /etc/apt/keyrings/docker.gpg
    echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.gpg]" \
         "https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
        > /etc/apt/sources.list.d/docker.list
    apt_update; APT_FRESH=1
    $APT install docker-ce docker-ce-cli containerd.io
fi
usermod -aG docker vagrant

echo "==> 3. desktop"
if ! installed xfce4-session lightdm; then
    apt_ready
    # the bento box already ships VirtualBox Guest Additions; installing the
    # distro's virtualbox-guest-* packages on top would conflict with them
    $APT install --no-install-recommends xserver-xorg xinit dbus-x11 \
        xfce4 xfce4-session xfce4-panel xfce4-terminal xfdesktop4 thunar mousepad \
        lightdm lightdm-gtk-greeter
fi
mkdir -p /etc/lightdm/lightdm.conf.d
printf '[Seat:*]\nautologin-user=vagrant\nautologin-user-timeout=0\nuser-session=xfce\n' \
    > /etc/lightdm/lightdm.conf.d/50-autologin.conf
groupadd -f autologin
groupadd -f nopasswdlogin
usermod -aG autologin,nopasswdlogin vagrant
systemctl set-default graphical.target
systemctl enable lightdm

echo "==> 4. GNS3 and wireshark"
# GNS3 is pinned to 2.2.55, the version the projects are saved with. The GNS3
# PPA now has only 2.2.63, whose gns3-gui needs PyQt6 - not packaged for
# Ubuntu 22.04 - and the 2.2.55 .debs are gone from it. So GNS3 itself comes
# from PyPI, into a venv at the path the old .deb used, with Qt (PyQt5) from
# Ubuntu; ubridge and dynamips still come from the PPA.
GNS3_VERSION=2.2.55
GNS3_VENV=/usr/share/gns3/gns3-gui
GNS3_PKGS="ubridge dynamips wireshark python3-venv python3-pyqt5 python3-pyqt5.qtsvg python3-pyqt5.qtwebsockets"
gns3_ready() {
    [ "$("$GNS3_VENV/bin/python" -c 'import gns3server.version as v; print(v.__version__)' 2>/dev/null)" = "$GNS3_VERSION" ] \
        && [ "$("$GNS3_VENV/bin/python" -c 'import gns3.version as v; print(v.__version__)' 2>/dev/null)" = "$GNS3_VERSION" ]
}
# checked per package: a run that stopped after GNS3 but before wireshark
# must still install wireshark the next time
if ! installed $GNS3_PKGS; then
    add-apt-repository -y --no-update ppa:gns3/ppa
    apt_update; APT_FRESH=1
    # let a normal user run ubridge (GNS3's link plumbing) and capture packets
    echo "ubridge ubridge/install-setuid boolean true" | debconf-set-selections
    echo "wireshark-common wireshark-common/install-setuid boolean true" | debconf-set-selections
    $APT install ubridge dynamips python3-venv python3-pyqt5 python3-pyqt5.qtsvg python3-pyqt5.qtwebsockets
    $APT install --no-install-recommends wireshark
fi
if ! gns3_ready; then
    rm -rf "$GNS3_VENV"
    # --system-site-packages: the venv sees Ubuntu's PyQt5
    python3 -m venv --system-site-packages "$GNS3_VENV"
    "$GNS3_VENV/bin/pip" install -q --retries 10 "gns3-server==$GNS3_VERSION" "gns3-gui==$GNS3_VERSION"
    gns3_ready || { echo "GNS3 $GNS3_VERSION did not install in $GNS3_VENV" >&2; exit 1; }
fi
# same commands as the .deb gave: the venv's launchers, copied with the
# interpreter line the .deb had (bin/python, not the venv's bin/python3), so
# the process reads "$GNS3_VENV/bin/python /usr/bin/gns3" - what
# gns3-open.sh looks for to tell whether GNS3 is running.
for cmd in gns3 gns3server; do
    rm -f "/usr/bin/$cmd"           # an older run made it a link into the venv
    sed "1s|.*|#!$GNS3_VENV/bin/python|" "$GNS3_VENV/bin/$cmd" > "/usr/bin/$cmd"
    chmod 755 "/usr/bin/$cmd"
done
usermod -aG ubridge,wireshark,kvm vagrant

echo "==> 5. the two docker images (P1)"
docker build -q -t badass/host   /badass/P1/host
docker build -q -t badass/router /badass/P1/router

echo "==> 6. GNS3 settings and templates"
# GNS3 rewrites these files itself when it exits, so they are only written
# when they do not exist yet - a re-provision never undoes your own changes.
# Consoles: GNS3 defaults to xterm/gnome-terminal and never picks
# xfce4-terminal by itself - neither of the others is installed here.
gns3_profile() {
    local dir=$1 projects=$2 port=$3
    mkdir -p "$dir" "$projects" "$HOME_DIR/GNS3/images"
    [ -f "$dir/gns3_gui.conf" ] || cat > "$dir/gns3_gui.conf" <<JSON
{
    "MainWindow": {
        "hide_setup_wizard": true,
        "hide_getting_started_dialog": true,
        "check_for_update": false,
        "send_stats": false,
        "telnet_console_command": "xfce4-terminal --tab -T \"{name}\" -e \"telnet {host} {port}\""
    },
    "Servers": {
        "local_server": {
            "auto_start": true,
            "host": "127.0.0.1",
            "port": $port,
            "path": "/usr/bin/gns3server",
            "ubridge_path": "/usr/bin/ubridge",
            "images_path": "$HOME_DIR/GNS3/images",
            "projects_path": "$projects",
            "report_errors": false
        }
    },
    "version": "2.2.55"
}
JSON
    # A partial server profile left GNS3 waiting for the local server in a
    # fresh VM.
    if [ ! -f "$dir/gns3_server.conf" ]; then
        (
            umask 077
            cat > "$dir/gns3_server.conf" <<CONF
[Server]
host = 127.0.0.1
port = $port
images_path = $HOME_DIR/GNS3/images
projects_path = $projects
ubridge_path = /usr/bin/ubridge
report_errors = False
path = /usr/bin/gns3server
appliances_path = $HOME_DIR/GNS3/appliances
additional_images_paths =
symbols_path = $HOME_DIR/GNS3/symbols
configs_path = $HOME_DIR/GNS3/configs
auto_start = True
allow_console_from_anywhere = False
auth = True
user = admin
password = $(head -c 48 /dev/urandom | base64 | tr -dc A-Za-z0-9)
protocol = http
console_start_port_range = 5000
console_end_port_range = 10000
udp_start_port_range = 10000
udp_end_port_range = 20000
CONF
        )
    fi
    [ -f "$dir/gns3_controller.conf" ] ||
        cat < /badass/provision/gns3_controller.json > "$dir/gns3_controller.conf"
}
gns3_profile "$GNS3_CFG/profiles/ready" "$HOME_DIR/GNS3/ready" 3081

echo "==> 7. session: screen size, no screen blanking, GNS3 in the menu"
# The box's Guest Additions start the clipboard sharing themselves. They also
# pass the VM window's size to the VM as the screen's preferred mode, but
# nothing applies it - the screen stays 800x600. This applies it, so the
# screen follows the window.
cat > /usr/local/bin/badass-autoresize <<'SH'
#!/bin/sh
while sleep 1; do
    xrandr | sed -n "/^Virtual-1 /,/^[^ ]/p" | grep -m1 "+" | grep -q "\*" ||
        xrandr --output Virtual-1 --preferred
done
SH
chmod +x /usr/local/bin/badass-autoresize
rm -f /usr/local/bin/VBoxClient
mkdir -p "$HOME_DIR/.config/autostart" "$HOME_DIR/Desktop"
cat > "$HOME_DIR/.config/autostart/badass.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=BADASS session
Exec=sh -c "xset s off; xset -dpms; exec badass-autoresize"
DESKTOP
# GNS3 is not opened at login: "make up" opens it. The Applications menu's
# GNS3 does the same (started bare, GNS3 would open on its project dialog).
mkdir -p "$HOME_DIR/.local/share/applications"
printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=GNS3" "Comment=BADASS: P1, P2 and P3" \
    "Exec=/badass/scripts/gns3-open.sh" "Icon=gns3" "Categories=Network;" \
    > "$HOME_DIR/.local/share/applications/gns3.desktop"
ln -sfn /share "$HOME_DIR/Desktop/share"
chown -R vagrant:vagrant "$HOME_DIR/.config" "$HOME_DIR/.local" "$HOME_DIR/Desktop" "$HOME_DIR/GNS3"

echo "==> 8. boot cleanup"
# GNS3 creates a node's container when a project opens and deletes it when the
# project closes - always under the same name. Switch the VM off with a project
# open and the containers stay, so the next open fails with "409 Conflict ...
# container name is already in use". At boot nothing can be using them yet.
cat > /etc/systemd/system/gns3-cleanup.service <<'UNIT'
[Unit]
Description=Remove GNS3 containers and pid files left by an unclean shutdown
After=docker.service
Requires=docker.service
Before=display-manager.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'docker ps -aq --filter name=GNS3. | xargs -r docker rm -f; rm -f /home/vagrant/.config/GNS3/2.2/gns3_*.pid /home/vagrant/.config/GNS3/2.2/profiles/*/gns3_*.pid'

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable gns3-cleanup.service

echo "==> 9. the ready version: P1, P2, P2-multicast and P3, pre-built"
# only the missing ones: a re-provision ("vagrant provision") must not replace
# projects that already exist - rebuilding them is "make rebuild"
sudo -u vagrant -H python3 /badass/scripts/ready.py --if-missing \
    || echo "    not built now - make up builds the missing ones"

# On the first build the desktop was installed after boot, so nothing has
# started it yet; later boots start it by themselves.
systemctl is-active -q lightdm || systemctl start lightdm

echo "==> done"
