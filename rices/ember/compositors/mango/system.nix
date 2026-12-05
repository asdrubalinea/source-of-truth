{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
# NixOS half of the mango compositor layer: the compositor package, its portals,
# and the wayland-session entry the greeter lists (mango's derivation carries
# `providedSessions = [ "mango" ]`, which the module turns into a
# `services.displayManager.sessionPackages` entry — the same mechanism
# `programs.niri` uses). Furniture shared by both layers is in ../../system.nix.
#
# The module comes from mango's flake, not nixpkgs. It carries
# `disabledModules = [ "programs/wayland/mango.nix" ]`, so importing it REPLACES
# nixpkgs' own two-option module rather than fighting it — do not import both.
{
  imports = [inputs.mangowm.nixosModules.mango];

  programs.mango = {
    enable = true;
    # Pinned explicitly so the compositor greetd launches, the HM module's
    # config-validation binary, and the `mmsg` that ../../swayidle.nix calls at
    # idle are all one derivation.
    package = pkgs.mango;
  };

  # The package's session runs bare `mango`, and nothing stops
  # mango-session.target when it exits (niri-session does that for niri). So
  # graphical-session.target outlived the logout, noctalia & co restart-looped
  # every 2s and latched onto whichever compositor came up next (2026-12-01,
  # noctalia inside Plasma). Shadow that entry with one that tears the session
  # down on the way out: sessionData.desktops lndirs the session packages in
  # list order and keeps the first file of a name, hence mkBefore.
  services.displayManager.sessionPackages = lib.mkBefore [
    ((pkgs.writeTextDir "share/wayland-sessions/mango.desktop" ''
        [Desktop Entry]
        Type=Application
        Name=Mango
        Comment=mango WM
        DesktopNames=mango;wlroots
        Exec=${pkgs.writeShellScript "mango-session" ''
          ${config.programs.mango.package}/bin/mango "$@"
          rc=$?
          ${config.systemd.package}/bin/systemctl --user stop graphical-session.target
          exit $rc
        ''}
      '')
      // {providedSessions = ["mango"];})
  ];

  # NOTE: this module also sets `xdg.portal.wlr.enable = mkDefault true` and adds
  # xdg-desktop-portal-wlr system-wide, which is present in the niri session too.
  # Portal backends are selected per `XDG_CURRENT_DESKTOP`, and niri keeps its own
  # `xdg.portal.config.niri`, so the two should not interfere — but screencast
  # under niri is the thing to re-check first if it starts behaving oddly after
  # this lands. See "Known risks" in docs/adr/0012.
}
