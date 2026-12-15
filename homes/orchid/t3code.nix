# T3 Code's server, so tempest's desktop app (desktop/t3code.nix) can
# drive agents that run here. The firewall rule and linger that make it
# reachable and start it at boot are in hosts/orchid/system/t3code.nix.
#
# The llm-agents `t3code` wrapper already puts the agent CLIs (claude-code,
# codex, opencode, …) on PATH. `--lan` listens on the LAN and tailnet
# addresses, and the firewall opens the port on tailscale0 only, so in practice
# only the tailnet reaches it. A pairing code gates every new device: run
# `t3 auth pairing create --base-url http://orchid:3773` here and enter the
# printed code on tempest. A paired session lasts 30 days.
#
# The server's home is ~/.t3-desktop, whatever the name says. That directory
# was the desktop app's, and its embedded backend is where every thread since
# the server was set up went, out of tempest's reach, while the server sat on a
# stale ~/.t3. The server took over the directory the threads are in, with no
# file moved, and the app got an empty home of its own. ~/.t3 is the old copy.
{
  config,
  inputs,
  pkgs,
  ...
}: let
  t3code = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.t3code;
  serverHome = "${config.home.homeDirectory}/.t3-desktop";
  appHome = "${config.home.homeDirectory}/.t3-app";
in {
  # `t3 auth pairing create`, `t3 auth session list`, `t3 doctor` against the
  # server's home, which is not the default ~/.t3.
  home.packages = [t3code];
  home.sessionVariables.T3CODE_HOME = serverHome;

  # The desktop app (desktop/t3code.nix) would otherwise claim the home the
  # server below holds, and refuse to start. With its own home it pairs with
  # that server like tempest's app does, so both see one env. New threads
  # belong in that env: one made in the app's local env stays in appHome,
  # where tempest cannot see it.
  xdg.desktopEntries.t3code = {
    name = "T3 Code (Beta)";
    comment = "Control surface for coding agents";
    # --password-store: Electron picks the keyring by desktop, so under Plasma it
    # asked KWallet for the key that encrypts the saved connections, which lives
    # in gnome-keyring (the owner of org.freedesktop.secrets in every session
    # here), and showed no projects. Pinned, it's the same store everywhere.
    exec = "env T3CODE_HOME=${appHome} t3code-desktop --password-store=gnome-libsecret %U";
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
        "T3CODE_HOME=${serverHome}"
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
