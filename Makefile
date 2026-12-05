# BADASS - run from this folder on your machine.
#
#   make up        start the VM (the first time: build it, ~20 min) and open
#                  GNS3 on P3, fully made; other parts: File > Open project
#   make rebuild   rebuild P1, P2, P2-multicast and P3 from the node files,
#                  then open GNS3 - after editing a node file (quit GNS3 first)
#   make halt      shut the VM down cleanly
#   make destroy   shut the VM down cleanly, then delete it
#   make test      check the part open in GNS3 (or: make test P=p2)
#   make lint      shellcheck, ruff, basedpyright and the repo's own checks,
#                  on this machine (needs uv and shellcheck 0.11.0)
#
# Closing the VM's window also shuts it down cleanly.

up:
	vagrant up
	vagrant ssh -c /badass/scripts/gns3-open.sh

rebuild:
	vagrant up
	vagrant ssh -c '/badass/scripts/gns3-open.sh --rebuild'

halt:
	vagrant halt

destroy: halt
	vagrant destroy -f

test:
	vagrant ssh -c '/badass/scripts/check.sh $(P)'

lint:
	python3 lint/ratchet.py

lint-baseline:
	python3 lint/ratchet.py --update

.PHONY: up rebuild halt destroy test lint lint-baseline
