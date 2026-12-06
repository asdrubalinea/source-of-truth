# CachyOS VM on orchid

A libvirt domain, `cachyos`, built like `win11` ([gaming-vm.md](gaming-vm.md)):
it takes the RX 9070 XT, the chipset USB controller (keyboard, mouse receiver,
Bluetooth) and the 2 TB SanDisk Portable SSD while it runs, and is started from
the **CachyOS** greeter entry. The GPU hook, CPU pinning, USB lookup and
greeter session are shared with the other passthrough guests in
`hosts/orchid/system/passthrough-vm.nix`; only one of them runs at a time.
Config: `hosts/orchid/system/cachyos-vm.nix`.

| | |
|---|---|
| CPU | 7 cores / 14 threads (host cores 1–7), `host-passthrough` |
| RAM | 48 GiB (the host keeps ~13 GiB; the hook shrinks the ARC to ~2 GiB first) |
| Disk | `/var/lib/vms/cachyos/disk.raw`, 256 GiB sparse, `vda` |
| Installer | `/var/lib/vms/iso/cachyos.iso` |
| Network | virtio on the libvirt `default` NAT, host at `192.168.122.1` |
| Shared folder | `/home/irene/share`, read-only over virtiofs, tag `host` |
| Firmware | OVMF, Secure Boot off, no TPM |

## Setup

1. Put the CachyOS desktop ISO at `/var/lib/vms/iso/cachyos.iso`, then `apply`.
   `cachyos-define` creates the empty disk.
2. Log out, pick **CachyOS** in the greeter, log in. The disk is empty, so
   OVMF boots the ISO on the monitor; the keyboard and mouse are the guest's.
3. Install onto `vda`. Pick **ext4 or xfs and no encryption**: the disk is
   already a file on the host's ZFS-on-LUKS pool, so btrfs would be
   copy-on-write on top of copy-on-write. Snapshot from the host instead, with
   the VM off: `sudo zfs snapshot rpool/vms@before-upgrade`.
4. In the installed system: `sudo pacman -S qemu-guest-agent`, then
   `sudo systemctl start qemu-guest-agent`. `virsh shutdown cachyos` and
   `virsh domifaddr cachyos --source agent` then work from the host.

The ISO can stay where it is afterwards: the disk boots first.

## The shared folder

`/home/irene/share` on the host (the folder FreeBSD gets too), read-only:
virtiofsd itself refuses writes, so the guest can't remount it read-write.
In CachyOS, add to `/etc/fstab`:

    host /mnt/host virtiofs ro,nofail 0 0

virtiofs needs the guest's RAM to be shared memory, so the domain backs it with
a memfd, and the host sets `shmem_enabled` to `within_size` so that memory
still gets 2 MiB pages.

## The SanDisk SSD

The same disk Windows uses, so whatever filesystem it has now. If it is NTFS,
mount it with the kernel's `ntfs3` driver (an fstab line with `nofail`, so
CachyOS boots without it). Windows' Fast Startup leaves NTFS marked in use and
`ntfs3` then refuses to mount it read-write: shut Windows down with Shift held,
or turn Fast Startup off there.

## If it hangs

The host has no keyboard or screen while the VM runs. From tempest:
`ssh orchid virsh -c qemu:///system destroy cachyos`.
