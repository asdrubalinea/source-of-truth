{...}: {
  # Host-specific state only. The tmpfs-root core — /persist mounted early, the
  # machine-id + SSH host keys, /var/log, /home/irene's ownership, the nix build
  # dir redirect and the soft-reboot fixup — is modules/impermanence-root.nix,
  # shared with orchid. /nix, /persist and /var/lib/sbctl are owned by disko
  # (disks/tempest.nix).
  environment.persistence."/persist".directories = [
    # Network configuration
    "/etc/NetworkManager/system-connections"

    "/var/lib/bluetooth"

    # upower's charge/rate history. On tmpfs it restarted empty at every boot,
    # so there was never a record of what a night asleep or a day on battery
    # had cost; it also feeds upower's time-remaining estimate.
    "/var/lib/upower"

    # System-wide flatpak installs (services.flatpak / nix-flatpak). Without
    # this the repo + apps live on tmpfs root and are wiped every reboot, so
    # nix-flatpak re-adds the remote and re-downloads declared packages from
    # scratch on each boot (and any manual installs are simply lost).
    "/var/lib/flatpak"
    "/var/lib/tailscale"

    # The read-only vault mirror's store (services/vaultwarden-mirror.nix).
    "/var/lib/vaultwarden"

    # chrony's drift file (the oscillator's measured frequency error, so a boot
    # starts already trimmed instead of re-learning it over the first hour),
    # the RTC trim file, and the NTS cookies (modules/chrony.nix).
    {
      directory = "/var/lib/chrony";
      user = "chrony";
      group = "chrony";
      mode = "0750";
    }
  ];

  # programs.fuse.userAllowOther = true;
}
