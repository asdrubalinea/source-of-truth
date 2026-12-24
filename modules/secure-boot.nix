{lib, ...}: {
  # Boot Configuration
  boot = {
    loader = {
      systemd-boot.enable = lib.mkForce false;
    };

    lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
      # Bound how many signed UKIs accumulate on the ESP (2G on tempest).
      configurationLimit = 10;
      # Each new generation gets two boots to reach boot-complete.target
      # (systemd-bless-boot then drops the counter); after two failures
      # systemd-boot skips it for the next older entry. A headless box with
      # only a power cut for recovery needs that rollback on its own.
      bootCounting.initialTries = 2;
    };
  };
}
