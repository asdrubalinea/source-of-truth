{
  config,
  lib,
  pkgs,
  ...
}: let
  # startplasma pushes its whole environment into the systemd user manager
  # (dbus-update-activation-environment --systemd --all) and never takes it
  # back. irene lingers (./t3code.nix), so the manager outlives the session and
  # niri.service and every HM unit would later start with KDE_FULL_SESSION,
  # Plasma's XDG_CONFIG_DIRS, XCURSOR_THEME, GTK2_RC_FILES, ... So snapshot the
  # manager's environment before Plasma and put it back when Plasma exits.
  startPlasma = pkgs.writeShellScript "startplasma-clean" ''
    systemctl=${config.systemd.package}/bin/systemctl
    before=$($systemctl --user show-environment)

    # A compositor that exits leaves its session target up (mango-session.target
    # stayed active on 12-01), so noctalia and the rest keep restarting every 2s
    # and latch onto KWin's socket before startplasma says XDG_CURRENT_DESKTOP=KDE,
    # slipping past their ConditionEnvironment (homes/orchid.nix). Tear the old
    # session down and say KDE first, so Plasma's graphical-session.target starts
    # clean and the conditions see it.
    $systemctl --user stop graphical-session.target
    $systemctl --user set-environment XDG_CURRENT_DESKTOP=KDE

    # Plasma's own Qt theme inside Plasma, not ember's qtct, and the plugin/QML
    # paths plasma6 would otherwise export to every session via qt.enable
    # (turned off below). All restored on exit with the rest.
    # QT_WIDGETS_RHI: KWin here shows wl_shm windows as garbage (Konsole, Dolphin:
    # toolbar copies smeared over an unpainted window; fine under mango, fine via
    # XWayland, fine at any scale once the widgets render on the GPU instead).
    QT_WIDGETS_RHI=1 QT_WIDGETS_RHI_BACKEND=opengl \
      QT_QPA_PLATFORMTHEME=kde \
      QT_PLUGIN_PATH=/run/current-system/sw/${pkgs.qt6.qtbase.qtPluginPrefix} \
      QML2_IMPORT_PATH=/run/current-system/sw/${pkgs.qt6.qtbase.qtQmlPrefix} \
      ${pkgs.kdePackages.plasma-workspace}/bin/startplasma-wayland
    rc=$?

    added=$($systemctl --user show-environment | cut -d= -f1 | grep -vxF -f <(cut -d= -f1 <<<"$before"))
    [ -n "$added" ] && $systemctl --user unset-environment $added
    # show-environment prints values shell-quoted ($'...'), so eval reads them back.
    (eval "$(sed 's/^/export /' <<<"$before")" &&
      ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd $(cut -d= -f1 <<<"$before"))
    exit $rc
  '';
in {
  # KDE Plasma 6 to try, as irene, without touching what niri/mango look like.
  # Pick "Plasma" in tuigreet. Removing Plasma = dropping this file's import
  # (plus the ConditionEnvironment block in homes/orchid.nix).
  #
  # Plasma can't rewrite irene's KDE/GTK theme files: kdeglobals,
  # gtk-3.0/settings.ini, .gtkrc-2.0 are HM store symlinks, and KConfig resolves
  # a symlink before writing, so its writes to kdeglobals just fail. The flip
  # side: colour/font/global-theme changes made in System Settings don't stick.
  services.desktopManager.plasma6.enable = true;

  # Shadow plasma-workspace's own plasma.desktop with one that runs the wrapper
  # above: sessionData.desktops lndirs the session packages in list order and
  # keeps the first file of a name, so mkBefore makes this the only "Plasma".
  services.displayManager.sessionPackages = lib.mkBefore [
    ((pkgs.writeTextDir "share/wayland-sessions/plasma.desktop" ''
        [Desktop Entry]
        Type=Application
        Name=Plasma
        Exec=${startPlasma}
        DesktopNames=KDE
      '')
      // {providedSessions = ["plasma"];})
  ];

  # kde-gtk-config's kded module copies Plasma's theme, fonts and cursor into
  # dconf (org.gnome.desktop.interface) and the GTK settings files at every
  # Plasma start; dconf is read by every GTK/libadwaita app in niri too. The
  # package is in plasma6's required set, so turn the module off instead.
  environment.etc."xdg/kded6rc".text = ''
    [Module-gtkconfig]
    autoload=false
  '';

  # KWin takes its layout from kxkbrc, not from niri/mango's xkb settings, and
  # with none falls back to plain us: no dead keys, so no accented letters.
  # A system default only KDE reads; System Settings can still override it.
  environment.etc."xdg/kxkbrc".text = ''
    [Layout]
    Use=true
    LayoutList=us
    VariantList=intl
  '';

  # PowerDevil suspends after 15 idle minutes on AC by default; orchid must
  # never idle-suspend (it drops off the tailnet, see homes/orchid.nix's
  # swayidle note). 0 = no action. System Settings can still override it.
  environment.etc."xdg/powerdevilrc".text = ''
    [AC][SuspendAndShutdown]
    AutoSuspendAction=0
  '';

  # The rest of what plasma6 switches on for every session, put back:
  fonts.fontconfig.defaultFonts = lib.mkForce {
    # plasma6 prepends Hack/Noto; these mirror rices/ember/fonts.nix.
    monospace = ["JuliaMono"];
    sansSerif = ["JuliaMono"];
    serif = ["JuliaMono"];
    emoji = ["Noto Color Emoji"];
  };
  # Plasma adds ~/.config/kdedefaults to its own session's XDG_CONFIG_DIRS
  # itself; this global copy would only feed Breeze defaults to KDE apps in niri.
  environment.sessionVariables.XDG_CONFIG_DIRS = lib.mkForce ["/etc/xdg"];
  qt.enable = lib.mkForce false; # QT_PLUGIN_PATH/QML2_IMPORT_PATH for every Qt app
  programs.gdk-pixbuf.modulePackages = lib.mkForce []; # a new GDK_PIXBUF_MODULE_FILE for every GTK app
  # DrKonqi's "the application closed unexpectedly" window for crashing KDE apps.
  systemd.services."drkonqi-coredump-processor@".wantedBy = lib.mkForce [];
  programs.gnupg.agent.pinentryPackage = pkgs.pinentry-curses; # the default; plasma6 swaps in pinentry-qt
  programs.ssh.enableAskPassword = false; # SSH_ASKPASS=ksshaskpass, set globally
  xdg.icons.fallbackCursorThemes = []; # breeze_cursors as the default cursor
  services.power-profiles-daemon.enable = false; # a power policy for the whole machine
  services.geoclue2.enable = false; # its demo agent starts in every graphical session
  programs.kde-pim.enable = false; # akonadi and friends
  services.orca.enable = false; # screen reader

  # niri and mango set configPackages at normal priority, which drops plasma6's
  # mkDefault one, so Plasma would get no kde-portals.conf. It only applies when
  # XDG_CURRENT_DESKTOP=KDE, so adding it leaves the other sessions alone.
  xdg.portal.configPackages = [pkgs.kdePackages.plasma-workspace];
}
