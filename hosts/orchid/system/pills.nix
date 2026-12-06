{pkgs, ...}: let
  dir = "/persist/pills";
  python = pkgs.python3.withPackages (ps: [ps.python-telegram-bot] ++ ps.python-telegram-bot.optional-dependencies.job-queue);
in {
  # pills: the Telegram bot that reminds irene of her medicines and nags until
  # she confirms (github:asdrubalinea/pills, private). Everything lives in
  # ${dir}: the checkout in src/ (git pull + restart to update), config.toml
  # with the medicines and chat_id, pills.db with the dose history, and env
  # with TELEGRAM_TOKEN=... (irene, 0600). Until env exists the unit is
  # skipped rather than restart-looping; after creating it,
  # `systemctl start pills`.
  systemd.services.pills = {
    description = "Telegram medicine reminders";
    wantedBy = ["multi-user.target"];
    wants = ["network-online.target"];
    after = ["network-online.target"];
    unitConfig.ConditionPathExists = "${dir}/env";
    environment = {
      PILLS_CONFIG = "${dir}/config.toml";
      PYTHONDONTWRITEBYTECODE = "1";
    };
    serviceConfig = {
      User = "irene";
      Group = "users";
      WorkingDirectory = dir;
      EnvironmentFile = "${dir}/env";
      ExecStart = "${python}/bin/python3 ${dir}/src/bot.py";
      Restart = "always";
      RestartSec = 10;
      ProtectSystem = "strict";
      ReadWritePaths = [dir];
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      NoNewPrivileges = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"]; # AF_UNIX: DNS goes through resolved's socket
    };
  };
}
