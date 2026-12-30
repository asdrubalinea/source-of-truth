{pkgs, ...}: {
  environment.systemPackages = with pkgs; [
    curl
    git
    helix
    neovim
    xwayland-satellite
    libva-utils # vainfo — verify VA-API hardware video decode
    # iPhone sideloading over USB: pair, sign (zsign) and install IPAs.
    libimobiledevice
    ideviceinstaller
    zsign
    # `game-perf %command%` in a Steam game's launch options: the firmware's
    # performance power ceiling while the game runs, then back to what TLP had
    # set (balanced on AC, see hardware/framework-tlp-advanced.nix). An iGPU
    # game is the sustained load that ceiling is for; EPP is left alone, since
    # a hotter CPU only takes watts from the GPU. Not restored if Steam kills
    # the game with Stop; TLP sets it again on the next AC/battery change.
    (writeShellScriptBin "game-perf" ''
      f=$(echo /sys/class/platform-profile/*/profile)
      old=$(cat $f)
      echo performance > $f
      "$@"
      echo "$old" > $f
    '')
  ];

  # Lets game-perf write the platform profile without root.
  services.udev.extraRules = ''
    SUBSYSTEM=="platform-profile", RUN+="${pkgs.coreutils}/bin/chgrp wheel %S%p/profile", RUN+="${pkgs.coreutils}/bin/chmod g+w %S%p/profile"
  '';

  # usbmuxd is the daemon libimobiledevice talks to the iPhone through.
  services.usbmuxd.enable = true;

  environment.variables = {
    EDITOR = "${pkgs.helix}/bin/hx";
  };

  # Pin the VA-API driver to the native RDNA path. radeonsi is the correct
  # driver for this Strix Point iGPU's VCN video engine; pinning it stops libva
  # from mis-selecting the installed vdpau wrapper (libva-vdpau-driver), which
  # would route hardware video decode through a worse path. Harmless if decode
  # already works; verify with `vainfo`. This is AMD-specific machine policy, so
  # it lives with the host rather than in the ember rice (see CONTEXT.md).
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "radeonsi";
  };

  programs = {
    # Its UDP ports are opened on tailscale0 only, in networking.nix.
    mosh = {
      enable = true;
      openFirewall = false;
    };
    mtr.enable = true;

    # A Remote Play client of orchid (see orchid's gaming.nix); the open ports
    # are for LAN discovery. Pyrowave wants wired gigabit, not wifi. Games that
    # run here on the 860M take `game-perf %command%` (above).
    #
    # Under mango's Xwayland a game sees the panel's logical size (1646x1097 at
    # scale 1.75), not 2880x1920. `gamescope -f -w 1920 -h 1280 -- %command%`
    # gives it a display of whatever size is asked for, and hands that buffer
    # to the compositor to scale to the panel in one step.
    gamescope.enable = true;
    steam = {
      enable = true;
      remotePlay.openFirewall = true;
    };

    # Wireshark has to be system-level: the module creates the `wireshark`
    # group and installs a setcap'd dumpcap wrapper, so members capture without
    # sudo (irene is in that group — see users/irene.nix). Installing the
    # package from home-manager instead would give a GUI that can't see any
    # interface. `package` defaults to wireshark-cli (tshark only), hence the
    # override for the Qt GUI. USB capture stays off: programs.wireshark.usbmon
    # would open every usbmon device to the group, which is broader than the
    # RTL-SDR/SDRplay work needs.
    wireshark = {
      enable = true;
      package = pkgs.wireshark;
    };

    # No SSH support: gnome-keyring's gcr-ssh-agent is the ssh agent. With both,
    # SSH_AUTH_SOCK pointed at gpg-agent, which can't hold ML-DSA keys and, on
    # AddKeysToAgent, asks twice for a passphrase to re-wrap each key.
    gnupg.agent.enable = true;
    dconf.enable = true;

    appimage = {
      enable = true;
      binfmt = true;
    };
  };
}
