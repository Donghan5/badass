# BADASS - run from this folder on your machine.
#
#   make up        start the VM (the first time: build it, ~20 min) and open
#                  GNS3 on P3, fully made; other parts: File > Open project
#   make halt      shut the VM down cleanly
#   make destroy   shut the VM down cleanly, then delete it
#   make test      check the part open in GNS3 (or: make test P=p2)
#
# Closing the VM's window also shuts it down cleanly.

up:
	vagrant up
	vagrant ssh -c /badass/scripts/gns3-open.sh

halt:
	vagrant halt

destroy: halt
	vagrant destroy -f

test:
	vagrant ssh -c '/badass/scripts/check.sh $(P)'

.PHONY: up halt destroy test
