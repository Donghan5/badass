#!/bin/bash
# --------------------------------------------------------------------------
# Point GNS3 at the local server and skip its setup wizard, then open GNS3
# on login.  Templates and projects are made by hand in the GUI (README).
# Written once: re-provisioning keeps your GNS3 settings.
# --------------------------------------------------------------------------
set -euo pipefail

USER_HOME=/home/vagrant
CFG=$USER_HOME/.config/GNS3/2.2

mkdir -p "$CFG" "$USER_HOME/GNS3/projects" "$USER_HOME/.config/autostart"

if [ ! -f "$CFG/gns3_gui.conf" ]; then
    cat > "$CFG/gns3_gui.conf" <<'JSON'
{
    "MainWindow": {
        "hide_setup_wizard": true,
        "hide_getting_started_dialog": true,
        "check_for_update": false,
        "send_stats": false
    },
    "Servers": {
        "local_server": {
            "auto_start": true,
            "host": "127.0.0.1",
            "port": 3080,
            "path": "/usr/bin/gns3server",
            "ubridge_path": "/usr/bin/ubridge",
            "projects_path": "/home/vagrant/GNS3/projects",
            "images_path": "/home/vagrant/GNS3/images"
        }
    },
    "version": "2.2.55"
}
JSON
    echo "    wrote gns3_gui.conf"
fi

cat > "$USER_HOME/.config/autostart/gns3.desktop" <<'DK'
[Desktop Entry]
Type=Application
Name=GNS3
Exec=gns3
Terminal=false
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=5
DK

chown -R vagrant:vagrant "$USER_HOME/.config" "$USER_HOME/GNS3"
echo "==> GNS3 settings ready"
