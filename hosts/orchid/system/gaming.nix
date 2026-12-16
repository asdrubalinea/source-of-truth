{pkgs, ...}: {
  # Native gaming on the 9070 XT: Steam + Proton on Mesa RADV. The graphics
  # stack itself (hardware.graphics + enable32Bit, vulkan-tools) comes from
  # ../../../modules/hardware/gpu-amd.nix — RADV is Mesa's default AMD Vulkan
  # driver, so there is nothing to select. The win11 VM (./gaming-vm.nix) is
  # the other way to play; with passthrough on it borrows the same card, so
  # the two never overlap.
  #
  # Per-game launch options (Steam -> Properties -> General):
  #   mangohud gamemoderun %command%

  programs = {
    # System-level rather than home-manager: the module also turns on 32-bit
    # graphics (hardware.graphics.enable32Bit) and the controller udev rules.
    steam = {
      enable = true;
      # GE-Proton beside Valve's builds; pick it per game under Compatibility.
      extraCompatPackages = [pkgs.proton-ge-bin];

      # A "Steam (gamescope)" entry in tuigreet's session list (session.nix
      # reads sessionData.desktops): Big Picture on gamescope straight on DRM,
      # no niri underneath. This is the HDR route — niri has no colour
      # management (ADR 0009), so gamescope nested inside it cannot put an HDR
      # signal on the panel. HDR also has to be switched on once in Big
      # Picture -> Settings -> Display. VRR stays off as on the desktop:
      # QD-OLED + VRR flickers.
      #
      # The session file pins steam-gamescope by store path and tuigreet reads
      # the session list it was started with, so an edit to `args` only
      # reaches the greeter after greetd restarts (a reboot), not on switch.
      gamescopeSession = {
        enable = true;
        args = [
          "-W 3840"
          "-H 2160"
          "-r 165"
          "--hdr-enabled"
          # The OLED's connector on the 9070 XT. Unlike kanshi, gamescope
          # matches by connector, not EDID — with the portable BOE on HDMI-A-1
          # also lit it otherwise picks that one. Moving the OLED's cable to
          # another port means updating this.
          "--prefer-output DP-2"
        ];
        # The module's two defaults, plus -steamos3: without it Steam logs
        # "Initializing bluetooth manager: stub" and its Bluetooth page can't
        # pair or connect anything (AirPods, which wait for the host to dial
        # them, never came up). The flag also turns on SteamOS-only menus whose
        # helpers (steamos-update & co.) don't exist here; those just fail.
        steamArgs = ["-tenfoot" "-pipewire-dmabuf" "-steamos3"];
      };

      # Remote Play host for tempest (UDP 27031-27036, TCP 27036-27037). For
      # the Pyrowave codec turn on Settings -> Interface -> SteamRT3 client on
      # both ends, then pick it in tempest's Remote Play advanced client options.
      remotePlay.openFirewall = true;
      # dedicatedServer.openFirewall = true;
      # localNetworkGameTransfers.openFirewall = true;
    };

    # Nested gamescope under niri, for per-game upscaling or a frame cap.
    gamescope = {
      enable = true;
      # The Vulkan WSI layer gamescope needs for HDR and its own swapchain.
      enableWsi = true;
      # Left off: the cap_sys_nice wrapper fails inside Steam's bwrap sandbox.
      capSysNice = false;
    };

    # `gamemoderun`: performance governor and renice while a game runs. The
    # polkit rule that lets it switch governor without a prompt keys on the
    # `gamemode` group (users/irene.nix).
    gamemode.enable = true;
  };

  # NTSYNC: Wine's NT sync primitives in the kernel, which GE-Proton uses over
  # fsync whenever /dev/ntsync exists. The kernel builds it as a module
  # that nothing autoloads, and no udev rule in this system opens the node up.
  boot.kernelModules = ["ntsync"];
  services.udev.extraRules = ''
    KERNEL=="ntsync", MODE="0666"
  '';

  environment.systemPackages = with pkgs; [
    # Big Picture's "Switch to Desktop" runs this SteamOS command, which nothing
    # here provides, so the button did nothing. Quitting Steam ends gamescope
    # and the session with it, back to tuigreet to pick ember.
    (writeShellScriptBin "steamos-session-select" "exec steam -shutdown")
    mangohud
    # Proton outside Steam: `GAMEID=0 WINEPREFIX=~/Games/prefixes/<game> umu-run game.exe`.
    umu-launcher
  ];

  # umu-run's default Proton: the same GE-Proton Steam gets, from the store,
  # instead of umu downloading its own copy (PROTONPATH=GE-Proton) into ~/.local.
  environment.sessionVariables.PROTONPATH = "${pkgs.proton-ge-bin.steamcompattool}";
}
