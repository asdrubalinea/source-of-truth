# The target device is NOT hard-coded — same rule as disks/tempest.nix: it must
# be passed explicitly, so an accidental run hits the placeholder and fails fast.
#   ./disk-format orchid  /dev/disk/by-id/<target>
#   ./disk-install orchid /dev/disk/by-id/<target>
#
# Inert for the booted system: disko derives `fileSystems` from GPT partlabels,
# never from this path.
{device ? "/dev/disk/by-id/REPLACE-WITH-TARGET-DEVICE-AT-INSTALL-TIME", ...}: {
  # orchid disk layout: ZFS-on-LUKS, same shape as tempest (ADR 0001).
  #
  #   GPT
  #   ├── ESP    (4G, vfat)            → /boot   (systemd-boot; UKI headroom)
  #   └── luks   (100%, LUKS2)         → "crypt"  (--sector-size 4096)
  #         └── LVM PV → VG "pool"
  #               ├── root (95%)       → zpool "rpool"
  #               └── swap (64G)       plain LV, overflow only
  #
  # Fixed at install time; none of it can change without reformatting. LUKS
  # rather than ZFS-native encryption so TPM2 auto-unlock works as on tempest —
  # which matters more here, orchid being headless with no one at the console to
  # type a passphrase. LVM so swap stays a plain LV inside one container.
  #
  # 4K alignment, on the NEW drive BEFORE disk-format:
  #   nvme id-ns /dev/nvme0n1 | grep lbaf      # find a 4096-byte LBA format
  #   nvme format /dev/nvme0n1 --lbaf=<index>  # DESTRUCTIVE — fresh drive only
  # then ashift=12 and --sector-size 4096 below align natively.
  disko.devices = {
    disk = {
      main = {
        type = "disk";
        # Supplied by the caller (see the file header). Always a stable by-id
        # path (model+serial) — NOT /dev/sdX or /dev/nvme0n1, which re-enumerate.
        device = device;
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "4G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                # No "nofail" — see the note in disks/tempest.nix: nofail makes
                # disko's install-time mount exit 0 when the partlabel symlink
                # isn't ready, swallowing a missing /boot until systemd-boot
                # fails much later. Fail loudly instead.
                mountOptions = [
                  "defaults"
                  "nosuid"
                  "nodev"
                  "umask=0077"
                ];
              };
            };

            luks = {
              size = "100%";
              content = {
                type = "luks";
                name = "crypt";
                extraOpenArgs = [];
                # Format-time only — cannot change without reformatting.
                extraFormatArgs = ["--sector-size 4096"];
                settings = {
                  allowDiscards = true;
                };

                content = {
                  type = "lvm_pv";
                  vg = "pool";
                };
              };
            };
          };
        };
      };
    };

    # MUST be declared here, not just as a hand-written fileSystems."/":
    # `disko-install` mounts only what lives under disko.devices, so without
    # this the install tree has no mounted root and nixos-install's systemd-boot
    # step aborts. disko emits the matching fileSystems."/" from this.
    #
    # 32G of 64G RAM, and a ceiling rather than an allocation (only used pages
    # are charged) — but /tmp lives here too, which is why the nix build
    # directory is pointed off it in system/persistence.nix.
    nodev."/" = {
      fsType = "tmpfs";
      mountOptions = [
        "defaults"
        "size=32G"
        "mode=755"
      ];
    };

    lvm_vg = {
      pool = {
        type = "lvm_vg";
        lvs = {
          # Deliberately NOT 100%: ZFS can't shrink, so the ~5% gap is what
          # lets swap grow later.
          #
          # COUPLING: root is created before swap (alphabetical LV order), so
          # swap must fit in that ~5% — this layout needs a drive of at least
          # ~1.3T, and fails loudly with "insufficient free space" otherwise.
          root = {
            size = "95%";
            content = {
              type = "zfs";
              pool = "rpool";
            };
          };

          # Plain LV, NEVER a zvol (that deadlocks under memory pressure).
          # Overflow only, NOT sized for hibernation: a ZFS root forces
          # `nohibernate`, and with 64 GiB of RAM "swap >= RAM" buys nothing.
          # 64G (16G until 2026-12-27) so a frozen desktop session, up to ~32 GiB,
          # can be pushed out at night while Strata locks ~47 GiB of RAM.
          swap = {
            size = "64G";
            content = {
              type = "swap";
            };
          };
        };
      };
    };

    zpool = {
      rpool = {
        type = "zpool";
        # Single-vdev pool on a 4K-sector NVMe.
        options.ashift = "12";

        rootFsOptions = {
          compression = "zstd";
          atime = "off";
          xattr = "sa";
          acltype = "posixacl";
          dnodesize = "auto"; # recommended pairing with xattr=sa
          mountpoint = "none";
          "com.sun:auto-snapshot" = "false";
        };

        datasets = {
          # Nix store: reproducible, never snapshotted.
          nix = {
            type = "zfs_fs";
            mountpoint = "/nix";
          };

          # Impermanence target: service/config state. Snapshotted by sanoid
          # (system/zfs.nix). neededForBoot is asserted in system/persistence.nix.
          persist = {
            type = "zfs_fs";
            mountpoint = "/persist";
            options."com.sun:auto-snapshot" = "true";
          };

          # /home on its own dataset so it carries an independent snapshot
          # policy, separate from churny service state. Crossing a dataset
          # boundary later means copying data, so the boundary is set now.
          "persist/home" = {
            type = "zfs_fs";
            mountpoint = "/persist/home";
            options."com.sun:auto-snapshot" = "true";
          };

          # Secure Boot signing keys (lanzaboote pkiBundle,
          # modules/secure-boot.nix), outside the snapshotted /persist.
          # Live orchid: sudo zfs create -o mountpoint=/var/lib/sbctl rpool/sbctl
          sbctl = {
            type = "zfs_fs";
            mountpoint = "/var/lib/sbctl";
          };

          # Docker's data root. Its own dataset so the zfs graph driver can
          # clone one child per layer, and so image churn stays outside the
          # snapshotted /persist. Inherits com.sun:auto-snapshot=false —
          # images are re-pullable.
          docker = {
            type = "zfs_fs";
            mountpoint = "/var/lib/docker";
          };

          # podman's rootful graphroot and rootless per-user roots, pointed
          # here instead of ~/.local/share/containers by
          # system/virtualization.nix. Same reasoning as the docker dataset.
          # Unlike docker this is plain overlay on one dataset, since podman
          # has no zfs driver in rootless mode.
          #
          # ocelot state disks (ADR 0013), one sparse raw image per dev VM, go
          # on vms for the same reason.
          #
          # NOTE: disko only runs at format time, so these document the layout
          # for the next install. On the live orchid, create them once by hand
          # BEFORE the first switch that enables podman, or both land on the
          # tmpfs root, i.e. in RAM:
          #   sudo zfs create -o mountpoint=/var/lib/containers rpool/containers
          #   sudo zfs create -o mountpoint=/var/lib/vms rpool/vms
          containers = {
            type = "zfs_fs";
            mountpoint = "/var/lib/containers";
          };
          vms = {
            type = "zfs_fs";
            mountpoint = "/var/lib/vms";
          };
          # The Windows gaming VM's raw disk (hosts/orchid/system/gaming-vm.nix).
          # 64K rather than 128K records: the guest writes in small NTFS
          # clusters, and a smaller record means less read-modify-write.
          # Live orchid: sudo zfs create -o recordsize=64K rpool/vms/win11
          "vms/win11" = {
            type = "zfs_fs";
            mountpoint = "/var/lib/vms/win11";
            options.recordsize = "64K";
          };
          # The FreeBSD VM's raw disk (hosts/orchid/system/bsd-vms.nix), for
          # the same reason: UFS writes 32K blocks.
          # Live orchid: sudo zfs create -o recordsize=64K rpool/vms/freebsd
          "vms/freebsd" = {
            type = "zfs_fs";
            mountpoint = "/var/lib/vms/freebsd";
            options.recordsize = "64K";
          };
          # A macOS VM's disk, created by hand and used by no host config yet;
          # declared so a reinstall keeps the layout. 64K like its siblings.
          # Live orchid: sudo zfs create -o recordsize=64K rpool/vms/macos
          "vms/macos" = {
            type = "zfs_fs";
            mountpoint = "/var/lib/vms/macos";
            options.recordsize = "64K";
          };

          # Half a terabyte of re-fetchable NARs, so its own dataset: never on
          # the tmpfs root, never in a snapshot, and unable to starve the pool —
          # the quota is the hard stop behind ncps' own LRU maxSize.
          ncps = {
            type = "zfs_fs";
            mountpoint = "/var/lib/ncps";
            options.quota = "560G";
          };

          # Strata's LLM weights (/persist/strata): 90-130 GB re-downloadable
          # files, so outside rpool/persist, where sanoid would hold a deleted
          # model for weeks. Already-compressed quants, read sequentially at
          # load.
          # Live orchid: sudo zfs create -o mountpoint=/persist/strata/models
          #   -o compression=off -o recordsize=1M -o atime=off rpool/models
          models = {
            type = "zfs_fs";
            mountpoint = "/persist/strata/models";
            options = {
              compression = "off";
              recordsize = "1M";
              atime = "off";
            };
          };

          # Photo archive, captioned in place by /persist/photo-catalog (XMP
          # sidecars beside each file). Its own dataset so its snapshot and
          # backup policy is separate from rpool/persist's churny state; large
          # already-compressed files, so 1M records.
          # Live orchid (done 2026-12-18):
          #   sudo zfs create -o mountpoint=/persist/Data -o recordsize=1M rpool/data
          data = {
            type = "zfs_fs";
            mountpoint = "/persist/Data";
            options.recordsize = "1M";
          };

          # Games (and the ~/share game dump): hundreds of re-downloadable GB
          # churned by updates, so out of /persist/home's snapshots, where an
          # uninstalled game stayed for six months. Mounted at their old home
          # paths so no launcher config changes. canmount=noauto keeps
          # zfs-mount from mounting them under the tmpfs /home/irene before
          # impermanence's bind; the fileSystems entry disko generates is
          # ordered after it instead.
          # Live orchid (done 2026-12-06, contents moved over with rsync):
          #   sudo zfs create -o canmount=noauto -o mountpoint=<path>
          #     -o recordsize=1M -o atime=off rpool/{games,games/steam,share}
          games = {
            type = "zfs_fs";
            mountpoint = "/home/irene/Games";
            options = {
              canmount = "noauto";
              recordsize = "1M";
              atime = "off";
            };
          };
          "games/steam" = {
            type = "zfs_fs";
            mountpoint = "/home/irene/.local/share/Steam";
            options = {
              canmount = "noauto";
              recordsize = "1M";
              atime = "off";
            };
          };
          share = {
            type = "zfs_fs";
            mountpoint = "/home/irene/share";
            options = {
              canmount = "noauto";
              recordsize = "1M";
              atime = "off";
            };
          };
          # ~/.cache: the most churned dir in home (shader and browser caches,
          # GBs a day), worthless in a snapshot. Same mount trick as games.
          # Live orchid: sudo zfs create -o canmount=noauto
          #   -o mountpoint=/home/irene/.cache -o atime=off rpool/cache
          cache = {
            type = "zfs_fs";
            mountpoint = "/home/irene/.cache";
            options = {
              canmount = "noauto";
              atime = "off";
            };
          };

          # Never mounted. A refreservation we can shrink to recover from a
          # 100%-full, write-wedged pool (ZFS is copy-on-write).
          reserved = {
            type = "zfs_fs";
            options = {
              mountpoint = "none";
              refreservation = "5G";
            };
          };
        };
      };
    };
  };
}
