{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: let
  arc-size = (
    pkgs.writeShellScriptBin "arc-size" ''
      cat /proc/spl/kstat/zfs/arcstats | grep '^size ' | awk '{ print $3 }' | awk '{ print $1 / (1024 * 1024 * 1024) " GiB" }'
    ''
  );

  nix-size = (
    pkgs.writeShellScriptBin "nix-size" ''
      zfs list -o name,used -t filesystem,volume -Hp | awk -v dataset='rpool/nix' '$1 == dataset { printf "%.0f GiB", $2/1024/1024/1024 }'
    ''
  );
in {
  imports = [
    # Desktop environment and theming — the ember rice, as on tempest
    # (declares rices.ember.*; enabled below).
    inputs.stylix.homeModules.stylix
    ../rices/ember
    ./orchid/monitors.nix # machine policy: monitor identity + mode (kanshi)
    ./orchid/lights.nix # machine policy: the desk strip sleeps with the monitors
    ./orchid/t3code.nix # T3 Code server for tempest's desktop app

    ../desktop/zed-editor
    ../desktop/helix.nix
    ../desktop/flow.nix
    ../desktop/mail
    ../desktop/obsidian.nix
    ../desktop/mimeapps.nix
    ../desktop/telegram-sandbox.nix # needs firejail: modules/firejail.nix
    ../desktop/hyfetch.nix

    # Applying and cleaning is `nh` (enabled in hosts/orchid/default.nix):
    # `nh os switch`, `nh home switch -b backup`, `nh clean all`.
    ../scripts/port-forward.nix
    ../scripts/keep-awake.nix
    ../scripts/claude-sandboxed.nix
    ../scripts/claude-notify.nix
    ../scripts/cage.nix
    # Needs rpool/vms first; see disks/orchid.nix.
    ../scripts/ocelot.nix
    ../scripts/sitrep.nix
    ../scripts/due-cuffie.nix
    # The PS5 Pro plays natively on the monitor; the monitor's analog out goes
    # into the rear (pink) mic jack, which the onboard ALC897 exposes as the
    # only available input route of its analog-stereo profile — so no port to
    # select. Mind "Rear Mic Boost" (alsamixer) if a line-level signal clips.
    (import ../scripts/ps5-audio.nix {
      capture = "alsa_input.pci-0000_11_00.6.analog-stereo";
      missing = "onboard analog input not found — is the alsa card profile off?";
    })

    ../misc/fish.nix
    ../desktop/tmux.nix
    ../desktop/zellij.nix

    ../desktop/home-packages.nix
    ../desktop/t3code.nix # the desktop app, themed from the rice
    ../desktop/opencode.nix
    ../desktop/ssh.nix
    ../desktop/starship.nix
    ../desktop/yt-dlp.nix
    ../desktop/hn-tui.nix
  ];

  # Both compositor layers, picked per login at the greeter — same as tempest
  # (ADR 0012). The monitor layout is kanshi, in ./orchid/monitors.nix.
  rices.ember = {
    enable = true;
    niri.enable = true;
    mango.enable = true;
  };

  # Machine policy: a lone tiled window on orchid's monitor goes edge to edge
  # with no gap and no border. mango only — niri can't match on window count.
  wayland.windowManager.mango.settings = {
    smart_gaps = lib.mkForce 1;
    no_border_when_single = 1;
  };

  # Machine policy: a readable terminal size on THIS machine's panels — stylix's
  # default 12 is too small here. 16, not the 14 it was: at scale 1.5 that is
  # the 32-pixel cell kitty's Spleen 16x32 is crisp at (rices/ember/kitty.nix).
  # Same seam as homes/tempest/default.nix (16).
  stylix.fonts.sizes.terminal = 16;

  # Machine policy: where this machine is. Stated twice — Noctalia geocodes a
  # place name (rices/ember/noctalia.nix keeps it from geolocating by IP), and
  # wlsunset below needs a lat/long.
  programs.noctalia.settings.location.address = "Las Palmas, Spain";

  services.wlsunset = {
    enable = true;
    latitude = 28.1235; # Las Palmas de Gran Canaria, Spain
    longitude = -15.4363;
  };

  # Machine policy: orchid's panel is an OLED, so it goes dark after 2 minutes
  # rather than the rice's 10 — a dark panel is the best burn-in protection.
  rices.ember.panelsOffAfter = 120;

  # Park wlsunset while the panels are dark. It pushes a new gamma table every
  # ~9s through dawn and dusk, and each push wakes the 9070 XT out of idle even
  # with every output powered off: +30 W at the wall for the 40 min of each
  # ramp, nobody at the desk for the morning one. Same timeout as the panels
  # going off; a list option, so this merges with the rice's timeouts.
  # On start it applies the current temperature at once, so resume shows no
  # step. An explicit stop doesn't trip the Restart=always below. --no-block
  # because swayidle runs commands synchronously.
  #
  # Deliberately no idle suspend (the rice's timer is a no-op on AC): a
  # suspended orchid drops off the tailnet, and nothing on the LAN is awake to
  # send it a Wake-on-LAN packet.
  services.swayidle.timeouts = [
    {
      timeout = config.rices.ember.panelsOffAfter;
      command = "${pkgs.systemd}/bin/systemctl --user --no-block stop wlsunset.service";
      resumeCommand = "${pkgs.systemd}/bin/systemctl --user --no-block start wlsunset.service";
    }
  ];

  # Keep the Wayland client services alive across a compositor restart: retry
  # forever, slowly, instead of burning systemd's 5 tries in half a second and
  # sitting dead. Same block as homes/tempest/default.nix, which has the full
  # story — including why wlsunset alone also needs Restart forced.
  systemd.user.services = lib.mkMerge [
    (lib.genAttrs ["swayidle" "kanshi" "wlsunset" "noctalia" "wayland-pipewire-idle-inhibit"] (_: {
      Unit.StartLimitIntervalSec = 0;
      Service.RestartSec = 2;
    }))
    {wlsunset.Service.Restart = lib.mkForce "always";}
    # Plasma (hosts/orchid/system/plasma.nix) reaches graphical-session.target
    # too: keep ember's bar, idle/lock chain and wlroots-only clients out of it.
    # (The HM modules of the last three already set WAYLAND_DISPLAY; kept.)
    {noctalia.Unit.ConditionEnvironment = "!XDG_CURRENT_DESKTOP=KDE";}
    # pip-follow's own module already requires NIRI_SOCKET, and two definitions
    # of this option conflict instead of merging, so this one carries both.
    {niri-pip-follow.Unit.ConditionEnvironment = lib.mkForce ["NIRI_SOCKET" "!XDG_CURRENT_DESKTOP=KDE"];}
    (lib.genAttrs ["swayidle" "kanshi" "wlsunset"] (_: {
      Unit.ConditionEnvironment = lib.mkForce ["WAYLAND_DISPLAY" "!XDG_CURRENT_DESKTOP=KDE"];
    }))
    {
      # Linger is already enabled in hosts/orchid/system/t3code.nix.
      # Same UID and config as the GUI: torrent state and paths stay intact.
      deluged = {
        Unit.Description = "Deluge download daemon";
        Service = {
          ExecStart = "${pkgs.deluge}/bin/deluged --do-not-daemonize --config ${config.xdg.configHome}/deluge --ui-interface 127.0.0.1 --port 58846";
          Restart = "on-failure";
          RestartSec = 5;
          TimeoutStopSec = 120;
          UMask = "0077";
        };
        Install.WantedBy = ["default.target"];
      };
    }
  ];

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;

  home = {
    username = "irene";
    homeDirectory = "/home/irene";
    stateVersion = "23.05";
  };

  home.sessionVariables = {
    EDITOR = "${pkgs.helix}/bin/hx";

    # distrobox probes podman, then docker, and both are enabled on this host
    # (system/virtualization.nix), so leave nothing to the probe: a broken
    # podman then says so instead of quietly using the rootful daemon.
    DBX_CONTAINER_MANAGER = "podman";
  };

  # Cargo's intermediate artifacts (deps, incremental, fingerprints: GBs per
  # build) go to ~/.cache, its own unsnapshotted dataset (disks/orchid.nix),
  # instead of each project's target/ in snapshotted ~/src. One dir per
  # workspace, so projects don't share a build lock; target/ keeps only the
  # final binaries. Needs cargo >= 1.91; older ones warn and ignore it.
  home.file.".cargo/config.toml".text = ''
    [build]
    build-dir = "/home/irene/.cache/cargo-build/{workspace-path-hash}"
  '';

  programs.emacs = {
    enable = false;
    package = pkgs.emacs-pgtk;
  };

  programs.git = {
    enable = true;
    signing.format = null;
    settings.user = {
      name = "Irene";
      email = "git@irene.foo";
    };
  };

  home.packages = [
    arc-size
    nix-size
  ];

  programs.nix-index = {
    enable = true;
    enableFishIntegration = true;
  };

  # Not brought back with the desktop: ../desktop/warp.nix (GUI terminal, and a
  # long from-source Rust build) and programs.vscode's FHS wrapper.
}
