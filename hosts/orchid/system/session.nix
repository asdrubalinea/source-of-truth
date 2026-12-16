{
  config,
  pkgs,
  ...
}: let
  # Mango preselected at every greeter start. tuigreet has no default-session
  # flag: it picks the remembered session, else the alphabetically first. So
  # the wrapper writes mango as the remembered one each time; F3 still picks
  # another for one login, and the next greeter is back on mango.
  sessions = "${config.services.displayManager.sessionData.desktops}/share/wayland-sessions";
  tuigreet = pkgs.writeShellScript "tuigreet-mango-default" ''
    echo ${sessions}/mango.desktop > /var/cache/tuigreet/lastsession-path
    exec ${pkgs.tuigreet}/bin/tuigreet "$@"
  '';
in {
  # Greeter for the ember rice. Same shape as hosts/tempest/system/session.nix
  # minus its machine policy: no soft-reboot autologin (orchid has no
  # Mod+Shift+R trigger, so `initial_session` is left unset and every greetd
  # start is a plain tuigreet) and no --battery readout.
  #
  # The 9070 XT drives the desktop, so a running session holds its DRM node and,
  # with passthrough on, the win11 hook (./gaming-vm.nix) refuses to start the
  # VM. So the VM is started from here instead: ./gaming-vm.nix adds a
  # "Windows 11" entry to the session list below.

  # Unlocks the login keyring from the greetd PAM session.
  security.pam.services.greetd.enableGnomeKeyring = true;

  # HM (stylix, gtk) writes settings through dconf; without the system service
  # those writes fail at activation.
  programs.dconf.enable = true;

  # A short press on the case button powered orchid off on 2026-12-15 by
  # accident. Holding it down still forces the hardware off.
  services.logind.settings.Login.HandlePowerKey = "ignore";

  services.greetd = {
    enable = true;
    settings.default_session = {
      # `--sessions` must be `sessionData.desktops`, not /run/current-system/sw —
      # see the long note in hosts/tempest/system/session.nix.
      command = builtins.concatStringsSep " " [
        "${tuigreet}"
        "--time"
        "--asterisks"
        "--remember"
        "--remember-session"
        "--greeting 'NixOS/amd64 (orchid) (tty${toString config.services.greetd.settings.terminal.vt})'"
        "--theme 'container=black;border=darkgray;title=white;greet=darkgray;prompt=white;input=white;action=darkgray;button=yellow;time=darkgray;text=white'"
        "--sessions ${sessions}"
      ];
      user = "greeter";
    };
  };

  # Helium's toolbar and tabs in a dark Miku teal: the case LEDs' and desk strip's
  # look until the trans flag (2026-12-06), #39C5BB, at 16 %
  # lightness. Chromium paints the frame in exactly this colour and derives the
  # tabs from it, so #39C5BB itself was a glaring slab beside the dark pages and
  # the dark bar, with dark text on it (2026-12-05). Helium is
  # Chromium and reads /etc/chromium/policies, which is all this option writes: it
  # installs no browser. A policy locks the colour on this machine only; tempest
  # keeps whatever the roaming profile says.
  programs.chromium = {
    enable = true;
    extraOpts.BrowserThemeColor = "#163B38";
  };
}
