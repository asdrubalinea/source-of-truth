{...}: let
  media = "/persist/Data/Immich";
in {
  # Immich: the photo library, served at photos.irene.foo by caddy
  # (services/caddy/orchid.Caddyfile), reachable over tailscale only. The
  # iPhone app backs the camera roll up here; the synced archive,
  # /persist/Data/Pictures, is added by hand in the web UI as an external
  # library, excluding **/.stversions/** and **/.stfolder/** (syncthing's).
  services.immich = {
    enable = true;
    host = "127.0.0.1";
    port = 2283;
    # Uploads on the photo dataset (rpool/data, disks/orchid.nix), beside the
    # archive, rather than /var/lib/immich on the tmpfs root.
    mediaLocation = media;
    # No accelerationDevices: face and search models run on the CPU, leaving
    # the 9070 XT to the captioner (/persist/photo-catalog) and to games.
  };

  # A non-default mediaLocation must exist and belong to immich already.
  systemd.tmpfiles.rules = ["d ${media} 0700 immich immich -"];

  environment.persistence."/persist".directories = [
    # Immich's database: albums, faces, the iPhone backup's record of what it
    # already sent. Losing it is re-importing everything.
    {
      directory = "/var/lib/postgresql";
      user = "postgres";
      group = "postgres";
      mode = "0750";
    }
    # The face/search models, so a boot does not download them again.
    {
      directory = "/var/cache/immich";
      user = "immich";
      group = "immich";
      mode = "0700";
    }
  ];

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [443];
}
