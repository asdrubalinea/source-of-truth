# BSD desktop VMs on orchid

Two libvirt domains, `openbsd` and `freebsd`, that get the RX 9070 XT and the
chipset USB controller (keyboard, mouse receiver) while they run, so the BSD
drives the monitor directly. Config: `hosts/orchid/system/bsd-vms.nix`; the
GPU hook, CPU pinning, USB lookup and greeter entries are shared with win11 in
`hosts/orchid/system/passthrough-vm.nix` and work exactly as described in
[gaming-vm.md](gaming-vm.md#how-the-gpu-moves). Only one of `openbsd`,
`freebsd` and `win11` runs at a time: the hook refuses the second.

| | OpenBSD | FreeBSD |
|---|---|---|
| CPU | 7 cores / 14 threads (host cores 1–7), `host-passthrough` | same |
| RAM | 16 GiB | 16 GiB |
| Disk | `/var/lib/vms/openbsd/disk.raw`, 256 GiB sparse, `sd0` | `/var/lib/vms/freebsd/disk.raw` on its own `rpool/vms/freebsd` (64K records, as win11's), 256 GiB sparse, `vtbd0` |
| Shared folder | none (no 9p client) | the host's `/home/irene/share`, at the same path in the guest |
| Installer | `/var/lib/vms/iso/openbsd.iso` | `/var/lib/vms/iso/freebsd.iso` |
| Network | `vio0`, always `192.168.122.10` | `vtnet0`, always `192.168.122.11` |
| Greeter entry | OpenBSD | FreeBSD |

Common to both: OVMF without Secure Boot, the libvirt `default` NAT with the
host at `192.168.122.1`, the 9070 XT's HDMI audio passed along with it, and a
serial console (`virsh console <name>`) as a fallback when the monitor stays
dark. The disks are created empty by `<name>-define` at the first switch.

## Setup

Put the installer ISO in place under exactly the name in the table, then
`apply`. Then log out, pick the entry in the greeter, log in. The disk is
empty, so OVMF boots the CD; the installer comes up on the monitor (EFI
framebuffer) and the keyboard is already the guest's.

**Without the card:** `passthrough = false` on a VM in `bsd-vms.nix` gives it
an emulated VGA over VNC instead, leaving the card and the USB controller to
the host. It then has no greeter entry and runs beside the desktop:
`virsh -c qemu:///system start <name>` and virt-manager. Good for installing
packages; Wayland itself needs the card (no DRM driver for the emulated VGA),
though a compositor runs nested in X for a first look.

The installer ISO can stay where it is afterwards: the disk boots first.
Delete it when you no longer need it.

**Filesystem:** the guest's disk is a file on the host's ZFS-on-LUKS pool,
so pick the plain filesystem (FFS on OpenBSD, UFS on FreeBSD), not ZFS, and
no disk encryption. Snapshot from the host instead, with the VM off:
`sudo zfs snapshot rpool/vms@before-upgrade` (FreeBSD alone:
`rpool/vms/freebsd@before-upgrade`).

## OpenBSD

```sh
# Check it against SHA256.sig with signify (nix shell nixpkgs#signify) and
# the release's openbsd-80-base.pub.
curl -LO https://cdn.openbsd.org/pub/OpenBSD/8.0/amd64/install80.iso
sudo cp install80.iso /var/lib/vms/iso/openbsd.iso
```

Installer: disk `sd0`, whole disk GPT, auto layout; network `vio0` with
DHCP; all sets from the CD; yes to xenodm for a graphical login.

At first boot `fw_update` fetches the amdgpu firmware. Reboot once more,
then the go/no-go check:

```sh
dmesg | grep -E 'amdgpu|drm'
```

`drm0 at amdgpu0` means accelerated X on the card. If amdgpu does not attach,
X still runs on the EFI framebuffer (`wsfb`): usable, unaccelerated.

Then, as root:

```sh
echo hw.smt=1 >>/etc/sysctl.conf      # use both threads of each core (OpenBSD's default is one)
pkg_add tailscale && rcctl enable tailscaled && rcctl start tailscaled && tailscale up
# A login prompt on the serial line:
sed -i 's|^tty00.*|tty00 "/usr/libexec/getty std.9600" vt220 on secure|' /etc/ttys
```

## FreeBSD

```sh
# The latest RELEASE's disc1 image; check it against CHECKSUM.SHA256 from the
# same directory (signed in the release announcement).
# https://download.freebsd.org/releases/amd64/amd64/ISO-IMAGES/
sudo cp FreeBSD-*-RELEASE-amd64-disc1.iso /var/lib/vms/iso/freebsd.iso
```

Installer (bsdinstall): partitioning **Auto (UFS)**, GPT, on `vtbd0`;
network `vtnet0` with DHCP; enable `sshd`; add `irene` to the `wheel` and
`video` groups.

Set up without the card (15.1): pkg on the `latest` branch
(`/usr/local/etc/pkg/repos/FreeBSD.conf` pointing `FreeBSD-ports` at
`latest` and `FreeBSD-ports-kmods` at `kmods_latest_1`), which carries mango
0.18, the host's version, so the ember config needs no keyword renames.
`fwget` only sees a card that is there, so the 9070 XT's firmware goes in by
name: `gpu-firmware-amd-kmod-{gc-12-0-1,psp-14-0-3,smu-14-0-3,sdma-7-0-1,dcn-4-0-1,vcn-5-0-0}`
beside `drm-612-kmod` (not `drm-latest-kmod`, which panicked on `kldload amdgpu`
with an RX 9070, and with Mesa 26.2 or newer: older Mesa says "unknown gfx version: 12.0";
freebsd/drm-kmod#462). Claude Code has no FreeBSD build, but its
`@anthropic-ai/claude-code-linux-x64` binary runs under the Linux ABI
(`linux_enable=YES`, `linux_base-rl9`).

After the first boot, as root, the graphics driver and its firmware:

```sh
pkg install drm-kmod          # picks the drm-kmod version that matches the release
fwget                         # installs the firmware for the GPU it finds
sysrc kld_list+=amdgpu
reboot
```

Then the go/no-go check:

```sh
dmesg | grep -E 'amdgpu|drm'
```

`[drm] Initialized amdgpu` means the card is driven. If it does not load,
Xorg's `scfb` driver still runs on the EFI framebuffer, unaccelerated. Then
a desktop (`pkg install xorg` plus a window manager, or `sway`) and:

```sh
pkg install tailscale && sysrc tailscaled_enable=YES && service tailscaled start && tailscale up
# A login prompt on the serial line: in /etc/ttys, change ttyu0's
# "onifconsole" to "on".
```

Daily-use tuning, done 2026-11-29 (from the VNC variant, over ssh):

```sh
sysrc -f /boot/loader.conf autoboot_delay=2   # the loader menu waits 2 s, not 10
# Same uid as on the host, so files in the shared folder are yours on both sides
pw usermod irene -u 1000 && find / -xdev -user 1001 -exec chown -h 1000 {} +
install -d -o irene -g irene /home/irene/share
# The share, from /etc/rc.local, not fstab: a p9fs line in fstab stops 15.x
# short of multi-user (FreeBSD bug 295422).
echo 'kldload -n virtio_p9fs && mount -t p9fs host /home/irene/share' >>/etc/rc.local
```

The domain copies the host's SMBIOS (`<smbios mode='host'/>`), so the guest
sees the ASRock board, not QEMU. FreeBSD's neofetch (hyfetch's backend)
reads the model from `smbios.system.version`, which ASRock left as "Default
string", so `~/.config/neofetch/config.conf` overrides it to show what Linux
shows:

```sh
get_model() { model=$(kenv -q smbios.system.product); }
```

TRIM, so what the guest deletes is freed on the host too (bsdinstall's
Auto UFS leaves it off). tunefs needs the root read-only, so once, from
single-user: `nextboot -k kernel -o "-s"`, reboot, then on `virsh console`
(the single-user shell is on the serial line): `tunefs -t enable /`, `reboot`.
The `console` line in `/etc/ttys` is `insecure`, so single-user asks for the
root password.

Files the guest creates in the share come out as `irene:root` on the host:
p9fs sends the user but not the group.

## Use

- **Start:** the greeter entry, as for Windows 11.
- **Stop:** `shutdown -p now` in the guest, or `virsh shutdown <name>` on the
  host (ACPI power button; both BSDs power off on it by default). On
  OpenBSD a plain `halt` without `-p` leaves the VM up and the screen black.
  The greeter returns when the domain is off.
- **ssh:** from the host to the guest's address in the table; from the guest
  to the host at `192.168.122.1`; from anywhere else, over tailscale.
- **Hung guest:** from tempest, `ssh orchid` then `virsh -c qemu:///system
  console <name>` (Ctrl+] to leave) or `virsh -c qemu:///system destroy
  <name>`.

## Known limits

- The open question for both is the 9070 XT (RDNA4): each BSD ports its
  amdgpu driver from Linux, some versions behind, and inside a VM. Nothing on
  the host can fix it if the driver does not attach.
- The TP-Link Bluetooth adapter goes to the guest with the controller.
  OpenBSD has no Bluetooth stack; on FreeBSD it may or may not work.
- OpenBSD has no shared folder with the host (no virtiofs or 9p client):
  scp, git. FreeBSD's p9fs does not cross mountpoints inside the shared
  folder (FreeBSD bug 288444), so keep it a plain directory.
- VRR and HDR: not expected.
- Install is by hand, not unattended like win11's.
