{
  inputs,
  lib,
  virtual ? false,
  ...
}: {
  imports =
    [
      # Hardware
      ./hardware.nix

      # System configuration
      ./system/boot.nix
      ./system/localization.nix
      ./system/networking.nix
      ./system/environment.nix
      ./system/services.nix
      # ./system/vaultwarden-export.nix
      ./system/virtualization.nix
      ./system/memory.nix
      ./system/llm.nix
      ./system/strata.nix
      ./system/t3code.nix
      ./system/immich.nix
      ./system/strata-exporter.nix
      ./system/tapo-exporter.nix
      ./system/govee-exporter.nix
      ./system/pills.nix # Telegram medicine reminders, state in /persist/pills
      ./system/fan-control.nix
      ./system/rgb-off.nix
      ./system/hw-alerts.nix
      ./system/gaming.nix
      ./system/gaming-vm.nix
      ./system/bsd-vms.nix
      ./system/win7-vm.nix
      ./system/cachyos-vm.nix
      ./system/session.nix
      ./system/plasma.nix # KDE Plasma to try, kept off niri/mango

      # User accounts
      ./users/irene.nix
      ./users/camilla.nix # plays on win11 (system/gaming-vm.nix)
      ./users/nixbench.nix # sandbox user for nix-bench (/persist/strata/nix-bench.md)

      # Shared hardware modules
      ../../hardware/bluetooth.nix
      ../../hardware/audio.nix
      ../../hardware/openlogi.nix
      ../../modules/hardware/gpu-amd.nix

      # System modules
      ../../modules/nix.nix
      ../../modules/security.nix
      ../../modules/dns.nix
      ../../modules/chrony.nix
      ../../modules/zfs-on-luks.nix
      ../../modules/impermanence-root.nix
      ../../modules/firejail.nix

      # Services
      ../../services/grafana/default.nix
      # ../../services/borg-backup.nix
      ../../services/caddy # photos.irene.foo (orchid.Caddyfile), for ./system/immich.nix
      ../../services/syncthing.nix # the Helium profile, roamed with tempest (docs/helium-sync.md)

      # --- Filesystem + boot layer: same shape as tempest (GPT + LUKS + LVM +
      #     swap + ZFS datasets + tmpfs root + impermanence). See disks/orchid.nix
      #     and docs/orchid-install.md. ---
      inputs.disko.nixosModules.disko
      inputs.impermanence.nixosModules.impermanence
      ../../disks/orchid.nix
      ./system/zfs.nix
      ./system/persistence.nix

      # Desktop environment — the ember rice, same as tempest: its NixOS half,
      # then one file per compositor layer, picked at the greeter
      # (./system/session.nix). The HM half is enabled in homes/orchid.nix.
      ../../rices/ember/system.nix
      ../../rices/ember/compositors/niri/system.nix
      ../../rices/ember/compositors/mango/system.nix
    ]
    ++ lib.optionals (!virtual) [
      # Secure Boot, so the bare-metal Windows on the second NVMe (which needs
      # it on) and NixOS boot from one menu. Signs against /var/lib/sbctl, so a
      # FRESH install must comment this out until `sbctl create-keys` has run,
      # as on tempest. Steps: docs/orchid-install.md, "Secure Boot".
      inputs.lanzaboote.nixosModules.lanzaboote
      ../../modules/secure-boot.nix
    ]
    ++ lib.optionals virtual [
      # --- QEMU clone only: guest sizing, home-manager as a NixOS module, and
      #     mkForce-off for the units that need credentials this VM has no
      #     business holding. ---
      ./vm.nix
    ];

  # `nh os switch` / `nh home switch` / `nh clean all` — replaces the old
  # config-apply / user-apply / system-clean wrappers. Sets NH_FLAKE so the
  # commands work from any directory.
  programs.nh = {
    enable = true;
    flake = "/persist/source-of-truth";

    # Weekly GC across system + user + home-manager profiles (nix.gc only ever
    # pruned the system one). See hosts/tempest/default.nix for the long note.
    clean = {
      enable = true;
      extraArgs = "--keep 5 --keep-since 7d";
    };
  };

  # Hold chrony's polling at 64 s instead of backing off to 17 min, so
  # frequency wander (this box swings between idle and full-load LLM runs) is
  # tracked closely. 64 s is still within public servers' usage terms. tempest
  # keeps the default backoff: it is on battery and its load is steadier.
  time.chronyMaxpoll = 6;

  # Mutually exclusive with programs.nh.clean; modules/nix.nix defaults it on.
  nix.gc.automatic = false;

  # Bumped from 23.05 for the reinstall: the pool is created fresh, so nothing
  # depends on the old value's state-dir choices. One consequence to know about:
  # vaultwarden's data dir is /var/lib/vaultwarden at >= 24.11, where 23.05 used
  # /var/lib/bitwarden_rs — restore the vault backup into the former. See
  # docs/orchid-install.md.
  system.stateVersion = "25.11";
}
