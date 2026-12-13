{
  lib,
  pkgs,
  config,
  ...
}:
with lib; let
  cfg = config.services.borg-backup;
  defaultExclude = [
    "**/Cache"
    "**/cache2"
    "**/node_modules*"
    "**/*_DEAD"
    "**/target"
    "**/venv"
    "**/.BurpSuite"
    "**/.android"
    "**/.cache"
    "**/.cargo"
    "**/.config"
    "**/.local"
    "**/.rustup"
    "**/.venv"

    # Dont backup VMs
    "*.iso"
    "*.qcow2"
    "*.vdi"
    "*.vmdk"
  ];
in {
  options.services.borg-backup = {
    enable = mkEnableOption "borg-backup";

    jobs = mkOption {
      description = "Borg jobs keyed by job name (becomes the archive prefix).";
      example = {
        home = {
          user = "irene";
          repo = "ssh://user@host:23/./backups/my-host-home";
          ssh_key_file = "/home/irene/.ssh/id_ed25519";
          password_file = "/persist/borg-home-backup/passphrase";
          paths = ["/home/irene"];
        };
      };
      default = {};
      type = types.attrsOf (types.submodule (
        {name, ...}: {
          options = {
            password_file = mkOption {type = types.str;};
            paths = mkOption {type = types.listOf types.path;};
            repo = mkOption {type = types.str;};
            ssh_key_file = mkOption {type = types.str;};
            user = mkOption {type = types.str;};
          };
        }
      ));
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.jobs != {};
        message = "services.borg-backup: set at least one job under `services.borg-backup.jobs`.";
      }
    ];

    services.borgbackup.jobs =
      mapAttrs
      (_jobName: jobCfg: {
        inherit (jobCfg) paths;
        inherit (jobCfg) repo;
        inherit (jobCfg) user;

        compression = "auto,zstd";
        environment.BORG_RSH = "ssh -i ${jobCfg.ssh_key_file}";
        exclude = defaultExclude;
        extraArgs = "--verbose";
        extraCreateArgs = "--stats";

        # Don't fail the whole job on per-file warnings (e.g. an unreadable file
        # on a degrading disk); the archive still completes.
        failOnWarnings = false;

        encryption = {
          mode = "repokey-blake2";
          passCommand = "cat ${jobCfg.password_file}";
        };

        startAt = "daily";
        # Laptop: catch up a run that was missed because the machine was
        # asleep/off at the scheduled time, instead of silently skipping it.
        persistentTimer = true;
      })
      cfg.jobs;

    # The persistent timer fires the instant a laptop resumes, before Wi-Fi and
    # DNS are back, and the run died on "Could not resolve hostname" with
    # nothing to retry it — so a machine asleep at midnight missed that day's
    # backup entirely. Retry every 5 min, six starts at most. `direct` keeps
    # OnFailure (the desktop notification) for the final failure only.
    systemd.services = mapAttrs' (jobName: _:
      nameValuePair "borgbackup-job-${jobName}" {
        unitConfig = {
          StartLimitIntervalSec = "1h";
          StartLimitBurst = 6;
        };
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = "5min";
          RestartMode = "direct";
        };
      })
    cfg.jobs;
  };
}
