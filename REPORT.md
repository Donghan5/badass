# Finding 1 — The first `make up` can build the GNS3 projects twice

## Summary

The first `make up` can run the project generator, `ready.py`, twice. If both builds succeed, the second build deletes and replaces the four projects from the first build.

## Code references

`make up` runs these two commands in order:

```makefile
up:
	vagrant up
	vagrant ssh -c /badass/scripts/gns3-open.sh
```

[Makefile](Makefile#L11-L13)

**First call.** When Vagrant provisions the VM, it runs `provision.sh`. This script calls the project generator. If the generator fails, the script prints a message and continues.

```bash
sudo -u vagrant -H python3 /badass/scripts/ready.py \
    || echo "    not built now - make up builds it anyway"
```

[Vagrantfile](Vagrantfile#L28) · [provision.sh](provision.sh#L254-L256)

**Second call.** After `vagrant up`, the Makefile runs `gns3-open.sh` in the VM. If the script detects an open GNS3 window, it exits. Otherwise, it calls the same generator before it opens P3.

```sh
python3 /badass/scripts/ready.py >/dev/null || exit 1    # fresh from the node files
```

[gns3-open.sh](scripts/gns3-open.sh#L8-L21)

On later runs, Vagrant usually skips provisioning. The launcher still calls the generator each time it opens GNS3. If GNS3 is already open, the launcher exits before it can apply changes to the node files. The README says that each `make up` applies these changes. [gns3-open.sh](scripts/gns3-open.sh#L8-L21) · [README.md](README.md#L24-L27)

## Effect

The generator deletes P1, P2, P2-multicast, and P3 before it starts the temporary GNS3 server. If the rebuild stops after deletion, some projects can be missing or incomplete. This finding comes from a code review. [Project list](scripts/ready.py#L59-L76) · [Deletion and build order](scripts/ready.py#L151-L176)

## Recommended change

1. Make `make up` open the existing P3 project.
2. Run the generator when a required project is missing or when the user requests a rebuild.
3. Keep the existing projects until the generator completes the replacement projects.
4. Update the README to show how to rebuild after a change to a node file.
