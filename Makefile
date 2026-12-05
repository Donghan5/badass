# BADASS - run from this folder on your machine.
#
#   make up        start the VM (the first time: build it, ~20 min) and open
#                  GNS3 on P3, fully made; other parts: File > Open project
#   make rebuild   rebuild P1, P2, P2-multicast and P3 from the node files,
#                  then open GNS3 - after editing a node file (quit GNS3 first)
#   make halt      shut the VM down cleanly
#   make destroy   shut the VM down cleanly, then delete it
#   make test      check the part open in GNS3 (or: make test P=p2)
#   make lint      shellcheck, ruff and the repo's own checks, on this machine
#                  (needs shellcheck and uv)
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
	@echo "==> shellcheck: provision.sh and scripts/*.sh (shell bugs: quoting, unchecked failures...)"
	@shellcheck provision.sh scripts/*.sh
	@echo "==> shellcheck as busybox sh: the node files P1-P3/routeur_* and host_* (run inside the containers)"
	@shellcheck -s busybox P*/routeur_* P*/host_*
	@echo "==> ruff: the Python scripts (syntax errors, undefined names, likely bugs)"
	@uvx ruff@0.17.6 check --quiet scripts lint
	@echo "==> repo checks: template ids in ready.py exist in provision/gns3_controller.json;"
	@echo "    no warning is switched off (noqa, shellcheck disable...) without a reason"
	@python3 lint/checks.py
	@echo "lint: all checks passed"

.PHONY: up rebuild halt destroy test lint
