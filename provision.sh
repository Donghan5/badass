#!/bin/bash
# ===========================================================================
#  BADASS VM - everything the VM needs, top to bottom. Run by "vagrant up";
#  safe to run again with "vagrant provision".
#
#   1. kernel modules     VXLAN and bridges, used inside the containers
#   2. docker             GNS3 builds its nodes out of docker containers
#   3. desktop            XFCE with autologin - GNS3 is a GUI
#   4. GNS3 + wireshark   wireshark opens when you capture a link
#   5. the two images     built from P1/host and P1/router
#   6. GNS3 settings      GNS3 profile "ready", with the two images registered
#                         as templates
#   7. session            screen follows the window; GNS3 in the Applications menu
#                         opens like make up
#   8. boot cleanup       remove what GNS3 leaves behind when the VM is
#                         switched off with a project open
#   9. ready version      build P1, P2, P2-multicast and P3 in profile "ready"
# ===========================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
APT="apt-get -y -qq -o Dpkg::Options::=--force-confold"
HOME_DIR=/home/vagrant
GNS3_CFG=$HOME_DIR/.config/GNS3/2.2

apt-get update -qq
$APT install --no-install-recommends ca-certificates curl gnupg lsb-release \
    software-properties-common make unzip

echo "==> 1. kernel modules"
printf 'vxlan\nbridge\n' > /etc/modules-load.d/badass.conf
modprobe vxlan
modprobe bridge

echo "==> 2. docker"
if ! command -v docker >/dev/null; then
    install -m0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
        | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.gpg]" \
         "https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
        > /etc/apt/sources.list.d/docker.list
    apt-get update -qq
    $APT install docker-ce docker-ce-cli containerd.io
fi
usermod -aG docker vagrant

echo "==> 3. desktop"
if ! dpkg -s xfce4-session >/dev/null 2>&1; then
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
if ! command -v gns3 >/dev/null; then
    add-apt-repository -y ppa:gns3/ppa
    apt-get update -qq
    # let a normal user run ubridge (GNS3's link plumbing) and capture packets
    echo "ubridge ubridge/install-setuid boolean true" | debconf-set-selections
    echo "wireshark-common wireshark-common/install-setuid boolean true" | debconf-set-selections
    $APT install gns3-server gns3-gui ubridge
    $APT install --no-install-recommends wireshark
fi
usermod -aG ubridge,wireshark,kvm vagrant

echo "==> 5. the two docker images (P1)"
docker build -q -t badass/host   /badass/P1/host
docker build -q -t badass/router /badass/P1/router

echo "==> 6. GNS3 settings and templates"
# GNS3 profile "ready": its own settings, templates, server port (3081) and
# projects folder (~/GNS3/ready, built in step 9).
#
# GNS3 rewrites these files itself when it exits, so they are only written
# when they do not exist yet - a re-provision never undoes your own changes.
# Consoles: GNS3 defaults to xterm/gnome-terminal and never picks
# xfce4-terminal by itself - neither of the others is installed here.
gns3_profile() {    # gns3_profile <settings dir> <projects dir> <server port>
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
    # Write the full server profile on first boot. The partial profile left
    # GNS3 waiting for the local server in a fresh VM.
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
    [ -f "$dir/gns3_controller.conf" ] || cat > "$dir/gns3_controller.conf" <<'JSON'
{
    "templates": [
        {
            "template_id": "dbaed0c6-d89d-5b86-bdd2-8e2a42887bbd",
            "template_type": "docker",
            "name": "badass host",
            "image": "badass/host:latest",
            "category": "guest",
            "symbol": ":/symbols/docker_guest.svg",
            "default_name_format": "host_pzinurov-{0}",
            "adapters": 2,
            "console_type": "telnet",
            "console_auto_start": false,
            "console_http_path": "/",
            "console_http_port": 80,
            "console_resolution": "1024x768",
            "start_command": "",
            "environment": "",
            "extra_hosts": "",
            "extra_volumes": [],
            "custom_adapters": [],
            "usage": "",
            "compute_id": "local",
            "builtin": false
        },
        {
            "template_id": "9c0edc46-ff18-57bb-93bf-6400ceb85c67",
            "template_type": "docker",
            "name": "badass router",
            "image": "badass/router:latest",
            "category": "router",
            "symbol": ":/symbols/classic/route_switch_processor.svg",
            "default_name_format": "routeur_pzinurov-{0}",
            "adapters": 4,
            "console_type": "telnet",
            "console_auto_start": false,
            "console_http_path": "/",
            "console_http_port": 80,
            "console_resolution": "1024x768",
            "start_command": "",
            "environment": "",
            "extra_hosts": "",
            "extra_volumes": [],
            "custom_adapters": [],
            "usage": "",
            "compute_id": "local",
            "builtin": false
        }
    ],
    "version": "2.2.55"
}
JSON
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
sudo -u vagrant -H python3 /badass/scripts/ready.py \
    || echo "    not built now - make up builds the missing ones"

# On the first build the desktop was installed after boot, so nothing has
# started it yet; later boots start it by themselves.
systemctl is-active -q lightdm || systemctl start lightdm

echo "==> done"
