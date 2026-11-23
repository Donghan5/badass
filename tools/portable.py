#!/usr/bin/env python3
"""Export gns3gen definitions with Docker images, or verify existing ZIPs.

GNS3 2.2 skips Docker images with include_images=yes. Our portable ZIPs carry
docker-save archives and a restore script to run before importing into GNS3.
GUI edits are not exported: the committed configurations are the source.

The subject requires these ZIPs to be committed, images included, so they are
deliverables rather than build output. Two properties keep that affordable:

  * every ZIP entry is written with fixed metadata, so identical content
    produces an identical file instead of a new one stamped with the time;
  * a ZIP whose topology and images already match is left untouched.

Together they mean re-exporting is a no-op unless something really changed.
Without them each `export` wrote four new ~18 MB blobs into git history, for
good, whether or not anything had changed.
"""
import argparse
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import zipfile

import gns3gen

REPO = Path(__file__).resolve().parent.parent
IMAGES = {"host": gns3gen.IMG_HOST, "router": gns3gen.IMG_ROUTER}
IMAGES_TAR = "docker-images/images.tar"
RESTORE = '''#!/bin/sh
set -eu
cd "$(dirname "$0")"
docker load -i docker-images/images.tar
for name in host router; do
    docker image inspect "badass/$name:latest" >/dev/null
done
echo "Images loaded. Import the original .gns3project file in GNS3."
'''
IMPORT_NOTE = (
    "Inside the VM, unzip this archive into a temporary directory.\n"
    "Run: sh load-images.sh\n"
    "Then import the original .gns3project file in GNS3.\n"
    "P3: start routers first; hosts start without IPv4 addresses.\n"
)

# The earliest timestamp the ZIP format can store. Using a constant instead of
# "now" is what makes an unchanged export produce an unchanged file.
ZIP_EPOCH = (1980, 1, 1, 0, 0, 0)


def zip_entry(name, executable=False):
    """A ZIP member header with no build-time state in it."""
    info = zipfile.ZipInfo(name, date_time=ZIP_EPOCH)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.create_system = 3                      # Unix, so the mode below sticks
    info.external_attr = (0o755 if executable else 0o644) << 16
    return info


def normalize_tags(path):
    """Docker must load the short image tags even when Podman saved localhost/."""
    canonical = {}
    for image in IMAGES.values():
        canonical[image] = image
        canonical[f"localhost/{image}"] = image
    normalized = path.with_suffix(".normalized.tar")
    with tarfile.open(path) as source, tarfile.open(normalized, "w") as target:
        for member in source:
            data = source.extractfile(member) if member.isfile() else None
            if member.name == "manifest.json":
                manifest = json.load(data)
                if len(manifest) != len(IMAGES):
                    raise ValueError(f"Expected {len(IMAGES)} images in the save archive, "
                                     f"got {len(manifest)}")
                for entry in manifest:
                    tags = [canonical[tag] for tag in (entry.get("RepoTags") or [])
                            if tag in canonical]
                    if not tags:
                        raise ValueError(f"Unexpected image in the save archive: "
                                         f"{entry.get('RepoTags')}")
                    entry["RepoTags"] = [tags[0]]
                content = json.dumps(manifest).encode()
                member.size = len(content)
                data = io.BytesIO(content)
            target.addfile(member, data)
    os.replace(normalized, path)


def save_images(docker, path):
    """Save both images into one archive, so each shared layer is stored once.

    podman needs an explicit flag to put several images in a single archive and
    silently saves only the first one without it; docker does it by default and
    does not know the option. Probe rather than guess which runtime this is.
    """
    options = subprocess.run([docker, "image", "save", "--help"],
                             capture_output=True, text=True).stdout
    command = [docker, "image", "save", "-o", str(path)]
    if "--multi-image-archive" in options:
        command.append("--multi-image-archive")
    subprocess.run([*command, *IMAGES.values()], check=True)


def image_diff_ids(docker, image):
    """An image's layer content digests: they differ only if the image does."""
    probe = subprocess.run(
        [docker, "image", "inspect", "-f", "{{json .RootFS.Layers}}", image],
        capture_output=True, text=True)
    if probe.returncode != 0:
        raise SystemExit(f"{image}: not available to {docker} "
                         f"({probe.stderr.strip()}). Build it first: make images")
    return tuple(json.loads(probe.stdout))


def archived_diff_ids(archive):
    """{image: layer digests} for the images saved inside a portable ZIP."""
    blobs = {}
    with archive.open(IMAGES_TAR) as stream:
        with tarfile.open(fileobj=stream, mode="r|") as saved:
            for member in saved:
                # The manifest and the image configs are small; layer tars are
                # not. Keeping every small member sidesteps the fact that
                # docker, podman and OCI layouts name the config differently.
                if member.isfile() and member.size <= 1 << 18:
                    blobs[member.name] = saved.extractfile(member).read()
    found = {}
    for entry in json.loads(blobs["manifest.json"]):
        config = json.loads(blobs[entry["Config"]])
        for tag in entry.get("RepoTags") or []:
            found[tag] = tuple(config["rootfs"]["diff_ids"])
    return found


def unchanged(output, topology, current):
    """True when this ZIP already holds exactly this topology and these images.

    docker build is not reproducible: a rebuild writes new layer digests even
    when no input changed. Comparing content rather than bytes means a rebuild
    that produced the same image does not cost another blob in git history.
    Anything unreadable or unexpected counts as changed, so the fallback is
    always to re-export.
    """
    if not output.exists():
        return False
    try:
        with zipfile.ZipFile(output) as archive:
            if archive.read("project.gns3").decode() != topology:
                return False
            if archive.read("load-images.sh").decode() != RESTORE:
                return False
            if archive.read("IMPORT.txt").decode() != IMPORT_NOTE:
                return False
            return archived_diff_ids(archive) == current
    except (zipfile.BadZipFile, tarfile.TarError, UnicodeDecodeError,
            json.JSONDecodeError, KeyError, IndexError, TypeError):
        return False


def verify(path):
    with zipfile.ZipFile(path) as archive:
        if archive.testzip() is not None:
            raise ValueError("ZIP integrity check failed")
        project = json.loads(archive.read("project.gns3"))
        if project != gns3gen.project(project["name"]):
            raise ValueError("Topology differs from the source-defined project")
        members, manifest = {}, None
        with archive.open(IMAGES_TAR) as stream:
            with tarfile.open(fileobj=stream, mode="r|") as saved:
                for member in saved:
                    members[member.name] = member.size
                    if member.name == "manifest.json":
                        manifest = json.load(saved.extractfile(member))
        if not manifest:
            raise ValueError(f"{IMAGES_TAR}: missing Docker save manifest")
        for image in IMAGES.values():
            entries = [entry for entry in manifest
                       if {image, "localhost/" + image}.intersection(entry.get("RepoTags") or [])]
            if not entries:
                raise ValueError(f"{image}: missing image tag")
            for entry in entries:
                required = [entry["Config"], *entry["Layers"]]
                if not entry["Layers"] or any(members.get(item, 0) == 0 for item in required):
                    raise ValueError(f"{image}: missing image configuration or layers")
        if archive.read("load-images.sh").decode() != RESTORE:
            raise ValueError("Missing image restore script")
        if archive.read("IMPORT.txt").decode() != IMPORT_NOTE:
            raise ValueError("Missing import instructions")
    print(f"Verified topology, ZIP integrity and Docker image contents: {path}")


def export(names, docker):
    current = {image: image_diff_ids(docker, image) for image in IMAGES.values()}

    pending = []
    for name in names:
        output = REPO / name.split("-")[0] / f"{name}.gns3project"
        topology = json.dumps(gns3gen.project(name), indent=4, sort_keys=True) + "\n"
        if unchanged(output, topology, current):
            print(f"Unchanged, kept: {output}")
        else:
            pending.append((name, output, topology))
    if not pending:
        return

    with tempfile.TemporaryDirectory(prefix="badass-export-") as work:
        # One save for both images: docker stores each distinct layer once, so
        # the alpine base they share is no longer duplicated in every ZIP.
        saved = Path(work) / "images.tar"
        save_images(docker, saved)
        normalize_tags(saved)
        for name, output, topology in pending:
            fd, temporary = tempfile.mkstemp(prefix=f".{name}-", suffix=".tmp", dir=output.parent)
            os.close(fd)
            try:
                with zipfile.ZipFile(temporary, "w", compression=zipfile.ZIP_DEFLATED) as archive:
                    archive.writestr(zip_entry("project.gns3"), topology)
                    with open(saved, "rb") as source, \
                         archive.open(zip_entry(IMAGES_TAR), "w") as target:
                        shutil.copyfileobj(source, target)
                    archive.writestr(zip_entry("load-images.sh", executable=True), RESTORE)
                    archive.writestr(zip_entry("IMPORT.txt"), IMPORT_NOTE)
                verify(temporary)
                os.replace(temporary, output)
            finally:
                Path(temporary).unlink(missing_ok=True)
            print(f"Exported: {output}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    build = sub.add_parser("export")
    build.add_argument("projects", nargs="+", choices=list(gns3gen.PROJECTS))
    build.add_argument("--docker", default=os.environ.get("DOCKER", "docker"))
    check = sub.add_parser("verify")
    check.add_argument("archives", nargs="+", type=Path)
    args = parser.parse_args()
    if args.command == "export":
        export(args.projects, args.docker)
    else:
        for path in args.archives:
            verify(path)


if __name__ == "__main__":
    main()
