{...}: {
  # Host-specific state only; the tmpfs-root core is
  # modules/impermanence-root.nix, shared with tempest. /nix, /persist,
  # /var/lib/docker and /var/lib/ncps are owned by disko (disks/orchid.nix).
  #
  # Everything else stateful on this host already writes straight into /persist
  # by config (gitea, syncthing, diapee-bot, auxologico-check, the borg
  # passphrases, caddy's env file, the vaultwarden export) — these are the ones
  # that insist on /var/lib.
  environment.persistence."/persist".directories = [
    "/var/lib/bluetooth"
    "/var/lib/tailscale"

    # Vaultwarden's live store. orchid is the PRIMARY vault (tempest and hydra
    # run read-only mirrors of it via services/vaultwarden-mirror.nix), so
    # losing this is losing the vault.
    "/var/lib/vaultwarden"

    # Caddy's ACME account key and issued certificates. Without this every boot
    # re-requests certs and will hit Let's Encrypt rate limits.
    "/var/lib/caddy"

    "/var/lib/libvirt"

    # chrony's drift file (the oscillator's measured frequency error, so a boot
    # starts already trimmed instead of re-learning it over the first hour),
    # the RTC trim file, and the NTS cookies (modules/chrony.nix).
    {
      directory = "/var/lib/chrony";
      user = "chrony";
      group = "chrony";
      mode = "0750";
    }

    # The monitoring stack (services/grafana): dashboards state and the
    # Prometheus TSDB, which is the point — hang history must survive the reboot.
    "/var/lib/grafana"
    "/var/lib/prometheus2"
    "/var/lib/prometheus-node-exporter"
    # systemd-pstore moves the kernel's crash records out of the EFI variable
    # store here at boot (system/boot.nix: efi_pstore + kernel.panic_on_oops).
    # On a tmpfs root they would vanish with the next boot otherwise.
    "/var/lib/systemd/pstore"
  ];

  # ~/Pictures is the photo archive on its own dataset (rpool/data, in
  # disks/orchid.nix), so screenshots and saves from the desktop land where
  # syncthing (services/syncthing.nix) and Immich read. A bind and not the
  # dataset's own mountpoint: Immich runs as its own user and cannot get
  # through /home/irene (0700). The old ~/Pictures directory stays underneath,
  # hidden; its files were merged into /persist/Data/Pictures on 2026-12-18.
  fileSystems."/home/irene/Pictures" = {
    device = "/persist/Data/Pictures";
    fsType = "none";
    options = ["bind" "x-systemd.requires-mounts-for=/persist/Data"];
  };
}
