{
  config,
  lib,
  pkgs,
  ...
}: let
  pt = import ./passthrough-vm.nix {inherit config lib pkgs;};
  name = "cachyos";
  dir = "/var/lib/vms/${name}";
  disk = "${dir}/disk.raw";
  # Sparse, so only what the guest writes takes space on rpool. rpool had
  # 201G free when this was added (2026-11-25); if the guest fills it,
  # rpool/reserved still keeps the host writable.
  diskSize = "256G";
  installIso = "/var/lib/vms/iso/${name}.iso";

  # Same shape as win11 (./gaming-vm.nix): the 9070 XT, the chipset USB
  # controller, the SanDisk SSD, cores 1-7 pinned, the greeter entry and the
  # host-side hook. What differs is what a Linux guest wants: KVM's
  # paravirtual clock instead of Hyper-V enlightenments, a UTC clock, no
  # Secure Boot (CachyOS's loaders aren't signed), no TPM, and its own disk
  # image instead of the Crucial, which is Windows'. Setup: docs/cachyos-vm.md.
  domain = pkgs.writeText "${name}.xml" ''
    <domain type='kvm'>
      <name>${name}</name>
      <!-- Pinned: a re-define without a uuid fails ("already exists with uuid"). -->
      <uuid>c5e2e8a4-9222-4d2e-a4d1-00a39d1a636f</uuid>
      <!-- Leaves the host ~13 GiB of the 61 it sees: the hook shrinks the
           ARC to ~2 GiB before the start, and stops llama-cpp. -->
      <memory unit='GiB'>48</memory>
      <currentMemory unit='GiB'>48</currentMemory>
      <!-- Shared, because virtiofs needs it; still on 2 MiB pages through
           the shmem_enabled line below. -->
      <memoryBacking>
        <source type='memfd'/>
        <access mode='shared'/>
      </memoryBacking>
      <vcpu placement='static'>${toString pt.guestThreads}</vcpu>
      <iothreads>1</iothreads>
    ${pt.cputune}
      <os firmware='efi'>
        <type arch='x86_64' machine='pc-q35-11.1'>hvm</type>
        <firmware>
          <feature enabled='no' name='secure-boot'/>
          <feature enabled='no' name='enrolled-keys'/>
        </firmware>
      </os>
      <features>
        <acpi/>
        <apic/>
        <vmport state='off'/>
      </features>
      <cpu mode='host-passthrough' check='none' migratable='off'>
        <topology sockets='1' dies='1' clusters='1' cores='${toString (builtins.length pt.guestCores)}' threads='2'/>
        <cache mode='passthrough'/>
        <!-- So OVMF's 64-bit PCI window fits the 16 GiB Resizable BAR. -->
        <maxphysaddr mode='passthrough'/>
        <feature policy='require' name='topoext'/>
      </cpu>
      <clock offset='utc'>
        <timer name='kvmclock' present='yes'/>
        <timer name='hpet' present='no'/>
        <!-- discard turns off KVM's PIT reinjection, which would otherwise
             inhibit AVIC for the whole VM. Linux only reads the PIT once, at
             boot, to calibrate. -->
        <timer name='pit' tickpolicy='discard'/>
      </clock>
      <on_poweroff>destroy</on_poweroff>
      <on_reboot>restart</on_reboot>
      <on_crash>destroy</on_crash>
      <pm>
        <suspend-to-mem enabled='no'/>
        <suspend-to-disk enabled='no'/>
      </pm>
      <devices>
        <disk type='file' device='disk'>
          <driver name='qemu' type='raw' cache='none' io='io_uring' discard='unmap' iothread='1'/>
          <source file='${disk}'/>
          <target dev='vda' bus='virtio'/>
          <boot order='1'/>
        </disk>
        <!-- The installer. While the disk is empty OVMF falls through to it. -->
        <disk type='file' device='cdrom'>
          <driver name='qemu' type='raw'/>
          <source file='${installIso}' startupPolicy='optional'/>
          <target dev='sdb' bus='sata'/>
          <readonly/>
          <boot order='2'/>
        </disk>
        <!-- The folder FreeBSD shares (./bsd-vms.nix creates it), read-only:
             virtiofsd refuses the writes, so a remount in the guest can't
             lift it. Guest fstab: `host /mnt/host virtiofs ro,nofail 0 0`. -->
        <filesystem type='mount' accessmode='passthrough'>
          <driver type='virtiofs'/>
          <source dir='/home/irene/share'/>
          <target dir='host'/>
          <readonly/>
        </filesystem>
        <interface type='network'>
          <mac address='52:54:00:0b:5d:03'/>
          <source network='default'/>
          <model type='virtio'/>
          <driver name='vhost' queues='4'/>
        </interface>
    ${pt.gpuDevs}
    ${pt.usbDevs}
        <!-- The 2 TB SanDisk Portable SSD, as in win11: on the CPU's USB
             controller, so it goes over on its own; optional, so the VM
             starts without it. -->
        <hostdev mode='subsystem' type='usb' managed='yes'>
          <source startupPolicy='optional'>
            <vendor id='0x0781'/>
            <product id='0x55bb'/>
          </source>
        </hostdev>
        <!-- For qemu-guest-agent inside CachyOS: the guest's address from
             the agent, and a clean `virsh shutdown`. -->
        <channel type='unix'>
          <target type='virtio' name='org.qemu.guest_agent.0'/>
        </channel>
        <controller type='usb' model='qemu-xhci' ports='15'/>
        <video>
          <model type='none'/>
        </video>
        <rng model='virtio'>
          <backend model='random'>/dev/urandom</backend>
        </rng>
        <memballoon model='none'/>
      </devices>
    </domain>
  '';
in {
  virtualisation.libvirtd.hooks.qemu."${name}-gpu" = pt.hook name;

  # Re-defined at boot and on every switch, as win11's. The NVRAM is in
  # /var/lib/libvirt (system/persistence.nix).
  systemd.services."${name}-define" = {
    description = "Define the ${name} libvirt domain";
    after = ["libvirtd.service"];
    requires = ["libvirtd.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = [config.virtualisation.libvirtd.package pkgs.coreutils];
    script =
      pt.defineScript domain
      + ''
        [ -e ${disk} ] || truncate -s ${diskSize} ${disk}
      '';
  };

  services.displayManager.sessionPackages = [(pt.sessionEntry name "CachyOS")];

  # So libvirt finds virtiofsd for the shared folder.
  virtualisation.libvirtd.qemu.vhostUserPackages = [pkgs.virtiofsd];

  systemd.tmpfiles.rules = [
    "d ${dir} 0755 root root -"
    # The guest's shared (memfd) RAM is shmem, which defaults to `never` huge
    # pages; within_size gives it the 2 MiB pages anonymous THP gives win11.
    # tmpfs mounts, the root included, have their own huge= option.
    "w /sys/kernel/mm/transparent_hugepage/shmem_enabled - - - - within_size"
  ];
}
