{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.rices.ember;
  x = builtins.mapAttrs (_: v: "#${v}") (import ../../rgb-txt.nix);
  noctalia = lib.getExe config.programs.noctalia.package;

  # mango's own bar: the fvwm95 taskbar on a dark desk. waybar rather than
  # noctalia because GTK CSS can draw bevels and noctalia cannot, and a 2000
  # panel is bevels: raised buttons (light top-left edge, dark bottom-right),
  # pressed for what is current, sunken boxes for readouts. noctalia's own bar
  # hides itself under mango (../../noctalia-widgets.nix) and stays niri's.
  # Only the bar moves: launcher, notifications, OSD and lockscreen are still
  # noctalia's, reached from the two buttons at the ends.
  label = text: "<span color='${x.grey50}'>${text}</span>";

  # An LED bar of eight segments lit up to the reading, as on a control
  # panel's meters. waybar picks format-icons[i] by percentage, so entry i has
  # i lit; ▌ leaves each segment its own gap.
  meter = lib.genList (i:
    "<span color='${x.lcd}'>${lib.strings.replicate i "▌"}</span>"
    + "<span color='${x.grey27}'>${lib.strings.replicate (8 - i) "▌"}</span>") 9;

  # Etched grooves between the panel's sections: a module of one space at
  # 1px type, drawn as a dark line beside a light one in the CSS. waybar
  # hides a module whose text is empty, hence the space.
  grooves = ["custom/groove#a" "custom/groove#b" "custom/groove#c"];

  settings = position: {
    layer = "top";
    inherit position;
    height = 32;
    spacing = 0;

    modules-left = ["custom/host" "custom/groove#a" "mango/workspaces" "custom/groove#b" "wlr/taskbar"];
    modules-right = ["custom/xconsole" "cpu_graph" "load" "memory" "temperature" "battery" "wireplumber" "custom/groove#c" "clock" "custom/ctl"];

    # The machine's name on the first button as a ksh prompt reads it
    # (PS1='\h\$ ', "orchid$"), and like a prompt it takes a command: it opens
    # noctalia's launcher. Read at runtime, so the rice still names no host.
    "custom/host" = {
      exec = "${pkgs.nettools}/bin/hostname";
      interval = "once";
      format = "{}$";
      tooltip = false;
      on-click = "${noctalia} msg panel-toggle launcher";
    };

    # Q..P, as noctalia's patched pills read: the 40% board's number layer.
    "mango/workspaces" = {
      format = "{icon}";
      format-icons = lib.listToAttrs (lib.imap1 (i: k: lib.nameValuePair (toString i) k)
        ["Q" "W" "E" "R" "T" "Y" "U" "I" "O" "P"]);
      on-click = "activate";
    };

    "wlr/taskbar" = {
      format = "{title:.24}";
      tooltip = false;
      on-click = "activate";
      on-click-middle = "close";
    };

    # xconsole, which OpenBSD's login screen keeps in its corner: the last
    # kernel message. journalctl follows the kernel log and each line it
    # prints replaces the text; escaped, as a message can carry < or &.
    "custom/xconsole" = {
      exec = "${pkgs.systemd}/bin/journalctl -k -f -n 1 -o cat";
      restart-interval = 10;
      escape = true;
      max-length = 48;
      format = "${label "console"} {}";
      tooltip = false;
    };

    # xload, in a box.
    cpu_graph = {
      interval = 2;
      width = 64;
      datapoints = 32;
      tooltip = false;
    };
    load = {
      interval = 5;
      format = "${label "load"} {load1:.2f}";
      tooltip = false;
    };
    memory = {
      interval = 5;
      format = "${label "mem"} {icon} {used:.1f}G";
      format-icons = meter;
      tooltip = false;
    };
    # k10temp's Tctl, what noctalia's cpu_temp showed. 00:18.3 is where every
    # Zen part puts it, so this holds on both hosts without naming either.
    temperature = {
      hwmon-path-abs = "/sys/devices/pci0000:00/0000:00:18.3/hwmon";
      input-filename = "temp1_input";
      format = "${label "temp"} {temperatureC}°C";
      tooltip = false;
    };
    battery = {
      format = "${label "bat"} {icon} {capacity}%";
      format-icons = meter;
      tooltip = false;
    };
    wireplumber = {
      format = "${label "vol"} {icon} {volume}%";
      format-icons = meter;
      format-muted = "${label "vol"} mute";
      on-click = "${pkgs.pavucontrol}/bin/pavucontrol";
      tooltip = false;
    };
    # date(1), as on noctalia's bar.
    clock = {
      interval = 1;
      format = "{:%a %b %e %H:%M:%S %Z %Y}";
      tooltip = false;
    };
    # Wifi, bluetooth, notifications and the rest live in noctalia's panel.
    "custom/ctl" = {
      format = "ctl";
      tooltip = false;
      on-click = "${noctalia} msg panel-toggle control-center";
    };
  }
  // lib.genAttrs grooves (_: {
    format = " ";
    tooltip = false;
  });

  configFile = position: pkgs.writeText "mango-taskbar-${position}.json" (builtins.toJSON (settings position));

  # 2px bevels, Motif's depth: lit on the top-left edge, shadowed on the
  # bottom-right, GTK mitring the corners where the colours meet.
  raised = "border-color: ${x.grey52} ${x.black} ${x.black} ${x.grey52};";
  sunken = "border-color: ${x.black} ${x.grey52} ${x.grey52} ${x.black};";

  style = pkgs.writeText "mango-taskbar.css" ''
    /* Terminus at 16px: a bitmap size at every scale in use (16, 24, 32
       device px at 1, 1.5, 2), as on the title bars (./mango.nix). */
    * {
      font-family: "Terminus (TTF)";
      font-size: 16px;
      min-height: 0;
      border-radius: 0;
      box-shadow: none;
      text-shadow: none;
      background-image: none;
      outline-style: none;
    }

    window#waybar {
      background-color: ${x.grey19};
      color: ${x.buttonface};
    }
    /* The panel itself is raised: lit on the side away from the screen edge. */
    window#waybar.bottom { border-top: 1px solid ${x.grey52}; }
    window#waybar.top { border-bottom: 1px solid ${x.black}; }

    button, #custom-host, #custom-ctl {
      background-color: ${x.grey19};
      color: ${x.buttonface};
      border: 2px solid;
      ${raised}
      padding: 0 8px;
      margin: 4px 1px;
    }
    /* Nothing glowed under the pointer in 2000. */
    button:hover {
      background-color: ${x.grey19};
    }
    #workspaces button {
      padding: 0 5px;
    }
    #workspaces button.empty {
      color: ${x.grey50};
    }
    /* Pressed: the tag on screen and the focused window, in the focused
       title bar's colours. */
    #workspaces button.active, #taskbar button.active, button:active {
      background-color: ${x.midnightblue};
      color: ${x.white};
      ${sunken}
    }
    #workspaces button.urgent {
      background-color: ${x.amber};
      color: ${x.black};
    }
    #taskbar button {
      padding: 0 10px;
    }

    #custom-groove {
      font-size: 1px;
      padding: 0;
      margin: 5px 5px;
      border-left: 1px solid ${x.black};
      border-right: 1px solid ${x.grey52};
    }

    /* Readouts: an LCD behind a sunken bezel. */
    #custom-xconsole, #cpu_graph, #load, #memory, #temperature, #battery,
    #wireplumber, #clock {
      background-color: ${x.black};
      color: ${x.lcd};
      border: 2px solid;
      ${sunken}
      padding: 0 6px;
      margin: 4px 1px;
    }
  '';

  # Same edge as noctalia's bar, by the same rule (../../noctalia-widgets.nix):
  # odd ISO weeks bottom, even top, to spread the OLED's wear. shortcut: the
  # edge is picked when the taskbar starts, so a session that spans a Monday
  # keeps last week's edge until mango is next started.
  taskbar = pkgs.writeShellScript "mango-taskbar" ''
    if (( 10#$(${pkgs.coreutils}/bin/date +%V) % 2 )); then
      exec ${pkgs.waybar}/bin/waybar -c ${configFile "bottom"} -s ${style}
    else
      exec ${pkgs.waybar}/bin/waybar -c ${configFile "top"} -s ${style}
    fi
  '';
in {
  config = lib.mkIf (cfg.enable && cfg.mango.enable && cfg.shell == "noctalia") {
    systemd.user.services.mango-taskbar = {
      Unit = {
        Description = "mango's taskbar";
        PartOf = ["mango-session.target"];
        After = ["mango-session.target"];
      };
      Service = {
        ExecStart = "${taskbar}";
        Restart = "on-failure";
      };
      Install.WantedBy = ["mango-session.target"];
    };
  };
}
