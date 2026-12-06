# T3 Code's server, so tempest's desktop app (desktop/t3code.nix) can
# drive agents that run here. The firewall rule and linger that make it
# reachable and start it at boot are in hosts/orchid/system/t3code.nix.
#
# The llm-agents `t3code` wrapper already puts the agent CLIs (claude-code,
# codex, opencode, …) on PATH. `--lan` listens on the LAN and tailnet
# addresses, and the firewall opens the port on tailscale0 only, so in practice
# only the tailnet reaches it. A pairing code gates every new device: run
# `t3 pair` here and open the printed `t3code://pair` link on tempest once.
{
  config,
  inputs,
  pkgs,
  ...
}: let
  t3code = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.t3code;
in {
  # `t3 pair`, `t3 auth session list`, `t3 doctor` against the same ~/.t3.
  home.packages = [t3code];

  # The desktop app (desktop/t3code.nix) would otherwise claim ~/.t3,
  # which the server below holds, and refuse to start. With its own home it
  # pairs with that server like tempest's app does, so both see one env.
  xdg.desktopEntries.t3code = {
    name = "T3 Code (Beta)";
    comment = "Control surface for coding agents";
    # --password-store: Electron picks the keyring by desktop, so under Plasma it
    # asked KWallet for the key that encrypts the saved connections, which lives
    # in gnome-keyring (the owner of org.freedesktop.secrets in every session
    # here), and showed no projects. Pinned, it's the same store everywhere.
    exec = "env T3CODE_HOME=${config.home.homeDirectory}/.t3-desktop t3code-desktop --password-store=gnome-libsecret %U";
    icon = "t3code";
    categories = ["Development"];
    settings.StartupWMClass = "com.t3tools.T3Code";
  };

  systemd.user.services.t3code = {
    Unit.Description = "T3 Code server";
    Service = {
      ExecStart = "${t3code}/bin/t3 serve --lan --no-browser";
      Environment = [
        "T3CODE_PORT=3773"
        # The user manager's default PATH has /etc/profiles/per-user but not
        # standalone home-manager's profile, so agents and their terminals
        # would miss every home.packages tool without this.
        "PATH=${config.home.profileDirectory}/bin:/run/wrappers/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin"
      ];
      Restart = "on-failure";
    };
    Install.WantedBy = ["default.target"];
  };
}
