# ===========================================================================
#  BADASS - everything is driven from here.
#
#  On the host (where the Vagrantfile is):
#      make up          build/boot the VM, a VirtualBox window opens on GNS3
#      make gui         re-open the VM window
#      make ssh         shell inside the VM
#      make p1          run the part 1 checks inside the VM (no GUI needed)
#      make halt        / make destroy
#
#  Inside the VM you can call the lab directly:
#      sudo /badass/lab/run.sh test p1
# ===========================================================================
VM      ?= $(or $(BADASS_VM_NAME),badass-vm)
VAGRANT ?= vagrant

.PHONY: up gui ssh halt destroy reload provision images p1 p2 p2m p3 lab-down ps clean pack

up:
	$(VAGRANT) up

gui:
	VBoxManage startvm "$(VM)" --type gui

ssh:
	$(VAGRANT) ssh

halt:
	$(VAGRANT) halt

destroy:
	$(VAGRANT) destroy -f

reload:
	$(VAGRANT) reload --provision

## rebuild only the docker images inside the VM
images:
	$(VAGRANT) provision --provision-with images

## ---------------------------------------------------------------- the lab --
p1:
	$(VAGRANT) ssh -c 'sudo /badass/lab/run.sh test p1'

p2 p2m p3:
	$(VAGRANT) ssh -c 'sudo /badass/lab/run.sh test $@'

ps:
	$(VAGRANT) ssh -c 'sudo /badass/lab/run.sh ps'

lab-down:
	$(VAGRANT) ssh -c 'sudo /badass/lab/run.sh down'

## add the docker images to the portable projects exported from the GNS3 GUI
pack:
	$(VAGRANT) ssh -c 'cd /badass && sh tools/pack-images.sh P1/P1.gns3project P2/P2.gns3project P3/P3.gns3project'
