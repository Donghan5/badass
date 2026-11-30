# BADASS - the project VM: Ubuntu 22.04, XFCE, Docker and GNS3.
#
#   vagrant up          build and boot (make up does it for you)
#   vagrant provision   re-run provision.sh
#   vagrant destroy     delete the VM (make destroy shuts it down first)
Vagrant.configure("2") do |config|
  config.vm.box      = "bento/ubuntu-22.04"
  config.vm.hostname = "badass"

  # this repository, inside the VM: the images and node files are read from it
  config.vm.synced_folder ".", "/vagrant", disabled: true
  config.vm.synced_folder ".", "/badass"
  # drop box for files coming out of the VM: exports, captures, screenshots
  config.vm.synced_folder "share", "/share", create: true

  config.vm.provider "virtualbox" do |vb|
    vb.name   = "badass"
    vb.gui    = true
    vb.memory = 4096
    vb.cpus   = 4
    vb.customize ["modifyvm", :id, "--vram", "128", "--graphicscontroller", "vmsvga",
                  "--clipboard-mode", "bidirectional"]
    # closing the window shuts the VM down cleanly instead of pulling the plug
    # (a power-off in the middle of a write has already corrupted it once)
    vb.customize ["setextradata", :id, "GUI/DefaultCloseAction", "Shutdown"]
  end

  config.vm.provision "shell", path: "provision.sh"
end
