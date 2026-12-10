{
  inputs,
  lib,
  config,
  ...
}:
# Dux Modular Shell (DMS, ex-DankMaterialShell): the alternative shell leg to
# ./noctalia.nix, chosen with `rices.ember.shell = "dms"`. Same job — bar,
# launcher, notifications, wallpaper, clipboard, OSD — on Quickshell plus a Go
# backend (`dms`), which talks to niri and mango over their own IPC.
#
# Colours, fonts and transparency come from stylix's dank-material-shell target,
# which writes settings.json — so, as with noctalia's config.toml, the in-app
# settings GUI is read-only and offers to copy a change out for pasting here.
# session.json (wallpaper, light/dark) is pinned below, so it is read-only too.
#
# The compositor fragments `dms setup` writes (~/.config/{niri,mango}/dms/) are
# deliberately NOT included: the compositor layers own layout, binds and colours,
# so DMS's Settings → Compositor pages have nothing to act on here.
{
  imports = [inputs.dms.homeModules.dank-material-shell];

  config = lib.mkIf (config.rices.ember.enable && config.rices.ember.shell == "dms") {
    # DMS owns org.freedesktop.Notifications (the unit's BusName), as noctalia did.
    services.mako.enable = lib.mkForce false;

    programs.dank-material-shell = {
      enable = true;
      # A user service on graphical-session.target, like noctalia — so both
      # compositor layers start it and neither spawns it.
      systemd.enable = true;

      # stylix supplies the palette; matugen would derive a second one from the
      # wallpaper and, via its templates, rewrite GTK/Qt/kitty/wezterm/zen
      # themes over stylix's. Off at the package and at both template switches.
      enableDynamicTheming = false;

      # Key names: quickshell/Common/settings/SettingsSpec.js upstream and
      # DCommon/Common/settings/SharedSettingsSpec.js in dux-qml-common. An
      # unknown key is silently ignored, so a rename upstream shows up as a
      # default creeping back, not as an error.
      settings = {
        runDmsMatugenTemplates = false;
        runUserMatugenTemplates = false;

        # The display face, bar-only as under noctalia (see CONTEXT.md).
        # mkForce because the stylix target sets it from fonts.sansSerif;
        # displayFontFamily is the clock/heading face, DM Serif by default.
        fontFamily = lib.mkForce "Terminus (TTF)";
        displayFontFamily = "Terminus (TTF)";

        # Square everywhere, matching the flush bar: windows are the only
        # rounded things on screen (radius 12, set by the compositor layers).
        fixedRadius = 0;
        enableRippleEffects = false;
        # Shadows/elevation on a flush, bordered strip read as a second edge.
        m3ElevationEnabled = false;
        barElevationEnabled = false;
        notificationPopupShadowEnabled = false;

        # swayidle owns locking (./swayidle.nix runs swaylock on lock-session).
        # Left on, DMS answers the same logind Lock signal with its own
        # session-lock client and the two race for ext-session-lock.
        loginctlLockIntegration = false;

        # The OLED ground, as under noctalia: fit, not crop, letterboxed in its
        # own base00 so the edge marks survive non-16:9 panels.
        wallpaperFillMode = "Fit";
        wallpaperBackgroundColorMode = "custom";
        wallpaperBackgroundCustomColor = config.lib.stylix.colors.withHashtag.base00;

        clockFormat = "24h";

        # Noctalia's bar, carried over: flush, square, 1px hairline, no shadow,
        # same three lanes, no tray. Unset keys fall back per key to the
        # defaults in SettingsSpec.js's barConfigs.
        barConfigs = [
          {
            id = "default";
            name = "Main Bar";
            enabled = true;
            position = 0; # SettingsData.Position.Top
            screenPreferences = ["all"];
            showOnLastDisplay = true;

            attachToScreenEdge = true;
            squareCorners = true;
            gothCornersEnabled = false;
            borderEnabled = true;
            borderColor = "outline";
            borderThickness = 1;
            shadowIntensity = 0;
            autoHide = false;

            leftWidgets = [
              {
                id = "workspaceSwitcher";
                enabled = true;
                showWorkspaceIndex = true;
                # mango has 10 tags; only show the ones in use.
                showOccupiedWorkspacesOnly = true;
              }
              {
                id = "cpuUsage";
                enabled = true;
              }
              # GiB, not percent: "used" here counts ARC, GTT and zswap, so a
              # percentage of an unstated total says nothing (see noctalia-widgets.nix).
              {
                id = "memUsage";
                enabled = true;
                showInGb = true;
              }
              {
                id = "cpuTemp";
                enabled = true;
              }
            ];
            centerWidgets = [
              {
                id = "clock";
                enabled = true;
              }
            ];
            rightWidgets = [
              {
                id = "notificationButton";
                enabled = true;
              }
              {
                id = "battery";
                enabled = true;
              }
              # Volume and brightness live in the control-center button rather
              # than as widgets of their own.
              {
                id = "controlCenterButton";
                enabled = true;
                showAudioPercent = true;
                showBrightnessIcon = true;
              }
            ];
          }
        ];
      };

      # Pinned for the same reason noctalia's default.path was: the ground is
      # meant to stay put. This makes session.json read-only too, so night mode
      # (unused — wlsunset) and DND don't persist across restarts.
      session = let
        # The link ./wallpaper seeds, by path: reading home.file's source here
        # recurses, since xdg.stateFile is itself built on home.file.
        ground = "${config.home.homeDirectory}/Pictures/Wallpapers/xsetroot-darkslategrey.png";
      in {
        isLightMode = false;
        wallpaperPath = ground;
        wallpaperPathDark = ground;
        wallpaperPathLight = ground;
      };
    };
  };
}
