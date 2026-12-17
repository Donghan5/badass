#!/usr/bin/env python3
"""
Build the FULLY MADE projects: P1, P2, P2-multicast and P3, already drawn, in
their own GNS3 profile ("ready", projects in ~/GNS3/ready).

Every node is created exactly as you would by hand - from the two templates,
renamed, linked port to port - and the subject's annotations are drawn too
(the red ellipses, the blue "Leafs" rectangle, the notes). The only addition:
a node that has a file in P2/ or P3/ gets a copy of it in its project, under
/config, and a start command that runs it. So opening a project starts the
nodes (the projects are set to start them automatically) and each one
configures itself from the very same file you would paste into its console.

P3 is the exception, built for the evaluation's step-by-step sequence:
nothing starts on opening (auto_start=False), and its hosts get their file
in /config but no start command (configure_hosts=False) - a host starts with
no IP, and gets one only when you run "sh /config/host_pzinurov-N".

Run bare, it rebuilds these four projects and touches nothing else ("make
rebuild"). With --if-missing it builds only the ones that are missing and
leaves the others as they are - what "make up" and the VM's provisioning
run. A project that is rebuilt is kept aside until all the new ones are
built, and put back if the build fails.
"""
import base64
import configparser
import fcntl
import http.client
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from typing import cast

PROFILE_DIR = os.path.expanduser("~/.config/GNS3/2.2/profiles/ready")
PROJECTS = os.path.expanduser("~/GNS3/ready")
PREVIOUS = os.path.expanduser("~/GNS3/ready.previous")   # old projects, kept until the new ones are built
SET_ASIDE = ".set-aside"           # in PREVIOUS, once all are moved: what is being built
DISCARDED = os.path.expanduser("~/GNS3/ready.discarded")
BROKEN = os.path.expanduser("~/GNS3/ready.broken")
LOCK = os.path.expanduser("~/GNS3/ready.lock")
PORT = 3099                       # a private server, just for building
AUTH: dict[str, str] = {}         # set in main() if the profile's server wants a login
SERVER_START_TIMEOUT = 30
PROBE_TIMEOUT = 2
HOST_TEMPLATE = "dbaed0c6-d89d-5b86-bdd2-8e2a42887bbd"
ROUTER_TEMPLATE = "9c0edc46-ff18-57bb-93bf-6400ceb85c67"
SWITCH = "Ethernet switch"
ICON_SIZE = {HOST_TEMPLATE: (65, 59), ROUTER_TEMPLATE: (51, 66), SWITCH: (72, 32)}
LABEL = "font-family: TypeWriter;font-size: 10.0;font-weight: bold;fill: #000000;fill-opacity: 1.0;"
RED, BLUE = "#ff0000", "#4a90d9"
BEHIND_NODES, ABOVE_NODES = 0, 2


def ellipse(cx, cy, rx, ry, color):
    return ('<svg width="%d" height="%d"><ellipse cx="%d" cy="%d" rx="%d" ry="%d" fill="#ffffff" '
            'fill-opacity="0.0" stroke="%s" stroke-width="2" /></svg>' % (2*rx, 2*ry, rx, ry, rx, ry, color),
            cx - rx, cy - ry, BEHIND_NODES)

def rectangle(x, y, w, h, color):
    return ('<svg width="%d" height="%d"><rect width="%d" height="%d" fill="#ffffff" '
            'fill-opacity="0.0" stroke="%s" stroke-width="2" /></svg>' % (w, h, w, h, color),
            x, y, BEHIND_NODES)

def note(x, y, text):
    lines = text.split("\n")
    return ('<svg width="%d" height="%d"><text fill="#000000" fill-opacity="1.0" font-family="TypeWriter" '
            'font-size="10.0" font-weight="bold">%s</text></svg>' % (9 * max(map(len, lines)), 16 * len(lines), text),
            x, y, ABOVE_NODES)


# ------------------------------------- the topologies, laid out like the subject
# nodes: {name: (template, centre x, centre y)}    links: (node, port, node, port)
P2_NODES = {"Switch_pzinurov": (SWITCH, 0, -150),
            "routeur_pzinurov-1": (ROUTER_TEMPLATE, -190, -30), "routeur_pzinurov-2": (ROUTER_TEMPLATE, 190, -30),
            "host_pzinurov-1": (HOST_TEMPLATE, -280, 125), "host_pzinurov-2": (HOST_TEMPLATE, 280, 125)}
P2_LINKS = [("host_pzinurov-1", 1, "routeur_pzinurov-1", 1),
            ("routeur_pzinurov-1", 0, "Switch_pzinurov", 0),
            ("routeur_pzinurov-2", 0, "Switch_pzinurov", 1),
            ("host_pzinurov-2", 1, "routeur_pzinurov-2", 1)]
P2_DRAWINGS = [ellipse(0, -90, 290, 125, RED), note(295, -130, "VXLAN")]

TOPOLOGIES = {
    "P1": dict(files="P1", zoom=100, links=[], drawings=[],
               nodes={"host_pzinurov-1": (HOST_TEMPLATE, -150, 0), "routeur_pzinurov": (ROUTER_TEMPLATE, 100, -30)}),
    "P2": dict(files="P2", suffix="_s", zoom=90, nodes=P2_NODES, links=P2_LINKS, drawings=P2_DRAWINGS),
    "P2-multicast": dict(files="P2", suffix="_g", zoom=90, nodes=P2_NODES, links=P2_LINKS, drawings=P2_DRAWINGS),
    # P3 follows the evaluation: start the routers yourself (only type 3
    # routes), then one host with no IP (a type 2 appears), then the rest
    "P3": dict(files="P3", zoom=90, auto_start=False, configure_hosts=False,
               nodes={"routeur_pzinurov-1": (ROUTER_TEMPLATE, 0, -150),
                      "routeur_pzinurov-2": (ROUTER_TEMPLATE, -220, -30),
                      "routeur_pzinurov-3": (ROUTER_TEMPLATE, 0, -30),
                      "routeur_pzinurov-4": (ROUTER_TEMPLATE, 220, -30),
                      "host_pzinurov-1": (HOST_TEMPLATE, -220, 125), "host_pzinurov-2": (HOST_TEMPLATE, 0, 125),
                      "host_pzinurov-3": (HOST_TEMPLATE, 220, 125)},
               links=[("routeur_pzinurov-1", 0, "routeur_pzinurov-2", 0), ("routeur_pzinurov-1", 1, "routeur_pzinurov-3", 1),
                      ("routeur_pzinurov-1", 2, "routeur_pzinurov-4", 2), ("routeur_pzinurov-2", 1, "host_pzinurov-1", 1),
                      ("routeur_pzinurov-3", 0, "host_pzinurov-2", 0), ("routeur_pzinurov-4", 0, "host_pzinurov-3", 0)],
               drawings=[ellipse(0, -80, 340, 135, RED), note(235, -205, "OSPF\nLo + BGP"),
                         rectangle(-295, -100, 590, 130, BLUE), note(-288, -98, "Leafs"),
                         note(-55, -158, "RR")]),
}

# A start command replaces the image's CMD, so a router's must start the
# routing daemons itself.
START = {HOST_TEMPLATE: 'sh -c "sh /config/{f}; exec sh"',
         ROUTER_TEMPLATE: 'sh -c "/usr/lib/frr/frrinit.sh start >/dev/null; sh /config/{f}; exec sh"'}


def api(method, path, body=None):
    req = urllib.request.Request("http://127.0.0.1:%d/v2%s" % (PORT, path), method=method,
                                 data=None if body is None else json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json", **AUTH})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        sys.exit("GNS3 refused %s %s: %s" % (method, path, e.read().decode(errors="replace")))


def wait_for_server(server: subprocess.Popen[bytes]) -> None:
    deadline = time.monotonic() + SERVER_START_TIMEOUT
    probe = urllib.request.Request(f"http://127.0.0.1:{PORT}/v2/version", headers=AUTH)
    while (left := deadline - time.monotonic()) > 0:
        if server.poll() is None and answers_version(probe, min(PROBE_TIMEOUT, left)) and server.poll() is None:
            return
        if (status := server.poll()) is not None:
            sys.exit(f"gns3server exited (status {status}) before answering on port {PORT}")
        time.sleep(min(0.5, max(0.0, deadline - time.monotonic())))
    sys.exit(f"gns3server did not answer on port {PORT} within {SERVER_START_TIMEOUT} s")


def answers_version(probe: urllib.request.Request, timeout: float) -> bool:
    """GNS3 answered GET /version with its version, as JSON: it is ready for the API calls that follow."""
    try:
        response = cast("http.client.HTTPResponse", urllib.request.urlopen(probe, timeout=timeout))
        with response:
            body = cast("object", json.loads(response.read()))
    except urllib.error.HTTPError as e:
        sys.exit(f"GNS3 refused GET /version: HTTP {e.code} {e.reason}")
    except (OSError, ValueError, http.client.HTTPException):
        return False
    return isinstance(body, dict) and "version" in body


def stop(server: subprocess.Popen[bytes]) -> None:
    server.terminate()
    try:
        _ = server.wait(timeout=10)
    except subprocess.TimeoutExpired:
        server.kill()
        _ = server.wait()


def build(name, files, nodes, links, drawings, zoom, suffix="", auto_start=True, configure_hosts=True):
    path = os.path.join(PROJECTS, name)
    pid = api("POST", "/projects", {"name": name, "path": path})["project_id"]
    api("PUT", "/projects/" + pid, {"auto_start": auto_start, "show_interface_labels": True, "zoom": zoom})
    switch = [t["template_id"] for t in api("GET", "/templates") if t["name"] == SWITCH][0]

    ids, configs, self_configuring = {}, {}, 0
    for node, (tpl, cx, cy) in nodes.items():
        w, h = ICON_SIZE[tpl]
        n = api("POST", "/projects/%s/templates/%s" % (pid, switch if tpl == SWITCH else tpl),
                {"x": int(cx - w / 2), "y": int(cy - h / 2), "compute_id": "local"})
        props = {"name": node}
        f = node + suffix if os.path.isfile("/badass/%s/%s%s" % (files, node, suffix)) else node
        if tpl != SWITCH and os.path.isfile("/badass/%s/%s" % (files, f)):
            configs[n["node_id"]] = f          # the file always goes in /config
            props["properties"] = {"extra_volumes": ["/config"]}
            # a host left unconfigured keeps the template's empty start
            # command: the image's own /bin/sh, no address
            if tpl != HOST_TEMPLATE or configure_hosts:
                props["properties"]["start_command"] = START[tpl].format(f=f)
                self_configuring += 1
        api("PUT", "/projects/%s/nodes/%s" % (pid, n["node_id"]), props)
        ids[node] = (n["node_id"], tpl)

    # label each end with the port's own short name ("eth1"), as the GUI does
    # when you draw a link by hand - left out, GNS3 would write "1/0"
    short = {(n["node_id"], q["adapter_number"], q["port_number"]): q["short_name"]
             for n in api("GET", "/projects/%s/nodes" % pid) for q in n["ports"]}
    for a, pa, b, pb in links:
        ends = []
        for n, p in ((a, pa), (b, pb)):
            nid, tpl = ids[n]
            adapter, port = (0, p) if tpl == SWITCH else (p, 0)
            ends.append({"node_id": nid, "adapter_number": adapter, "port_number": port,
                         "label": {"text": short[(nid, adapter, port)], "style": LABEL}})
        api("POST", "/projects/%s/links" % pid, {"nodes": ends})

    for svg, x, y, z in drawings:
        _ = api("POST", f"/projects/{pid}/drawings", {"svg": svg, "x": x, "y": y, "z": z, "locked": z == BEHIND_NODES})
    api("POST", "/projects/%s/close" % pid)

    # the node's file goes where GNS3 keeps the node's /config folder
    for node_id, f in configs.items():
        dst = os.path.join(path, "project-files", "docker", node_id, "config")
        os.makedirs(dst, exist_ok=True)
        shutil.copy("/badass/%s/%s" % (files, f), dst)
    print("  %-13s %d nodes, %d links, %d self-configuring" % (name, len(nodes), len(links), self_configuring))


def remove(path):
    """Delete a project folder, even one holding files owned by root."""
    shutil.rmtree(path, ignore_errors=True)
    if os.path.exists(path):
        # A project that was open when the VM went down keeps files owned by
        # root (written by its nodes). Remove them the way they were made.
        parent, base = os.path.split(path)
        subprocess.run(["docker", "run", "--rm", "-v", parent + ":/p", "badass/host",
                        "rm", "-rf", "/p/" + base], check=True)


def restore_previous():
    """Undo a build that did not finish: PREVIOUS exists only while one runs.

    Safe to run again if it is itself cut short: each step looks at where the
    files are now, and never deletes a project it has already put back."""
    if not os.path.isdir(PREVIOUS):
        return
    marker = os.path.join(PREVIOUS, SET_ASIDE)
    if os.path.exists(marker):
        # All old ones were set aside, so what is in PROJECTS under a name
        # being built is new and maybe half made.
        with open(marker) as f:
            text = f.read()
        try:
            state = json.loads(text)
            build, had_old = state["build"], state["had_old"]
        except (ValueError, TypeError, KeyError):
            # An empty marker, from before it held JSON: that version always
            # rebuilt all four. Which of them had an old version is not known,
            # so take it that all did: a project with no old version in
            # PREVIOUS is then kept as it is, never deleted.
            build = had_old = list(TOPOLOGIES)
        for name in build:
            old = os.path.join(PREVIOUS, name)
            if name in had_old:
                if not os.path.exists(old):
                    continue                        # already put back
                remove(os.path.join(PROJECTS, name))
                os.rename(old, os.path.join(PROJECTS, name))
            else:
                remove(os.path.join(PROJECTS, name))
        os.remove(marker)
    else:
        # Cut short while setting aside: nothing new exists yet.
        for name in TOPOLOGIES:
            old = os.path.join(PREVIOUS, name)
            if os.path.exists(old):
                os.rename(old, os.path.join(PROJECTS, name))
        if os.path.exists(marker + ".tmp"):
            os.remove(marker + ".tmp")
    os.rmdir(PREVIOUS)


def usable(name):
    """The project's .gns3 file exists and reads as a GNS3 project.

    A .gns3 cut short (the VM switched off while GNS3 wrote it) can not be
    opened: it counts as missing, so it is built again. Its nodes are not
    compared with TOPOLOGIES - a project changed by hand in GNS3 is kept.
    A file that can not be READ (permissions, I/O error) says nothing about
    the project: stop, rather than replace a project that may be fine."""
    path = os.path.join(PROJECTS, name, name + ".gns3")
    try:
        with open(path, encoding="utf-8") as f:     # what GNS3 itself reads it as
            data = json.load(f)
    except FileNotFoundError:
        return False
    except ValueError:                              # not JSON, or not UTF-8
        return False
    except OSError as e:
        sys.exit("can not read %s (%s) - fix that, then run this again" % (path, e.strerror))
    # the fields GNS3 needs to load a project
    if not isinstance(data, dict) or data.get("type") != "topology":
        return False
    topology = data.get("topology")
    return (isinstance(data.get("project_id"), str) and isinstance(topology, dict)
            and all(isinstance(topology.get(k, []), list) for k in ("nodes", "links", "drawings")))


def missing():
    return [name for name in TOPOLOGIES if not usable(name)]


def main():
    global AUTH
    # One run at a time: a second run would take the first one's set-aside
    # projects for those of a run cut short and put them back mid-build. The
    # lock goes with the process, so a run cut short never leaves it held.
    os.makedirs(os.path.dirname(LOCK), exist_ok=True)
    lock = open(LOCK, "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit("another build of the fully made projects is running - wait for it, then run this again")

    if subprocess.run(["pgrep", "-f", "gns3.* --profile ready"], capture_output=True).returncode == 0:
        sys.exit("GNS3 (fully made) is open - quit it first, then run this again")

    # A build cut short (VM switched off) leaves the old projects set aside:
    # bring them back before anything else. Old ones already given up after a
    # finished build are just deleted.
    restore_previous()
    if os.path.exists(DISCARDED):
        remove(DISCARDED)
    names = missing() if "--if-missing" in sys.argv[1:] else list(TOPOLOGIES)
    if not names:
        return

    cfg = configparser.ConfigParser()
    cfg.read(os.path.join(PROFILE_DIR, "gns3_server.conf"))
    srv = cfg["Server"] if "Server" in cfg else {}
    if srv.get("auth", "false").lower() == "true":
        AUTH = {"Authorization": "Basic " + base64.b64encode(
            ("%s:%s" % (srv["user"], srv["password"])).encode()).decode()}

    # Move the old versions of the projects to build OUT of the projects
    # folder before starting the server: GNS3 registers every project it finds
    # there when it starts, and refuses to create a new one with the name of a
    # project it still knows. They are only set aside (a rename: instant,
    # works on root-owned files too) and deleted once all the new ones are
    # built; if the build fails they are put back. The other projects stay.
    os.makedirs(PROJECTS, exist_ok=True)
    os.makedirs(PREVIOUS)
    had_old = []
    for name in names:
        if os.path.exists(os.path.join(PROJECTS, name)):
            os.rename(os.path.join(PROJECTS, name), os.path.join(PREVIOUS, name))
            had_old.append(name)
    # what restore_previous needs to know; written whole or not at all
    marker = os.path.join(PREVIOUS, SET_ASIDE)
    with open(marker + ".tmp", "w") as f:
        json.dump({"build": names, "had_old": had_old}, f)
    os.replace(marker + ".tmp", marker)

    server = None
    try:
        server = subprocess.Popen(["gns3server", "--local", "--profile", "ready", "--port", str(PORT)],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        wait_for_server(server)
        print("fully made projects in %s:" % PROJECTS)
        for name in names:
            build(name, **TOPOLOGIES[name])
    except BaseException:
        if server:
            stop(server)
        restore_previous()
        print("build failed - the previous projects are back in place", file=sys.stderr)
        raise
    stop(server)
    # --if-missing replaced only unreadable projects: keep them, out of the
    # projects folder, in case something in them can still be recovered. If
    # this is cut short, restore_previous finds them gone and keeps the new
    # ones.
    if "--if-missing" in sys.argv[1:]:
        for name in had_old:
            kept = os.path.join(BROKEN, "%s-%s" % (name, time.strftime("%Y%m%d-%H%M%S")))
            os.makedirs(BROKEN, exist_ok=True)
            os.rename(os.path.join(PREVIOUS, name), kept)
            print("  %s could not be read: rebuilt; the old one is in %s" % (name, kept))
    # all built: the old ones can go. Renamed first, so that a delete cut
    # short is never mistaken for a build cut short (restore_previous).
    os.rename(PREVIOUS, DISCARDED)
    remove(DISCARDED)


if __name__ == "__main__":
    main()
