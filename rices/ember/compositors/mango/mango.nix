{
  config,
  pkgs,
  inputs,
  lib,
  ...
}: let
  cfg = config.rices.ember;

  # The chrome's rgb.txt palette, hex WITHOUT the leading '#': mango takes
  # colours as 0xRRGGBBAA, so the hex pairs are concatenated by hand below.
  x = import ../../rgb-txt.nix;
  colour = alpha: base: "0x${base}${alpha}";

  windowRules = import ./window-rules.nix;
  playClipboard = import ../../play-clipboard.nix {inherit pkgs;};
  sitrepHud = import ../../sitrep-hud.nix {inherit pkgs;};

  # mango has no built-in `screenshot` action, so both binds go through
  # grim/slurp. A script rather than an inline command because mango's bind
  # parser splits on commas, which a save-then-copy pipeline would not survive.
  screenshot = pkgs.writeShellScript "ember-screenshot" ''
    set -euo pipefail
    dir="''${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"
    ${pkgs.coreutils}/bin/mkdir -p "$dir"
    file="$dir/$(${pkgs.coreutils}/bin/date +%Y%m%d-%H%M%S).png"
    case "''${1:-region}" in
      region)
        # Freeze first: slurp waits for the user, so without this grim captures
        # whatever the screen drifted to while the region was drawn — a closed
        # menu, an expired tooltip. wayfreeze overlays a screencopy, slurp maps
        # above it, grim re-captures the same static pixels. Only `region` needs
        # it; `screen` grabs at keypress.
        ${pkgs.wayfreeze}/bin/wayfreeze &
        freeze=$!
        trap 'kill "$freeze" 2>/dev/null || true' EXIT
        # ponytail: fixed wait for the overlay to map. wayfreeze signals ready
        # only via --after-freeze-cmd, which would mean nesting the whole
        # slurp/grim pipeline in a quoted string. Raise if it ever races.
        sleep 0.15
        ${pkgs.grim}/bin/grim -g "$(${pkgs.slurp}/bin/slurp)" "$file"
        ;;
      screen) ${pkgs.grim}/bin/grim "$file" ;;
      *) exit 2 ;;
    esac
    ${pkgs.wl-clipboard}/bin/wl-copy < "$file"
  '';

  kitty = "${pkgs.kitty}/bin/kitty";

  # --- Even split (Mod+G) ---------------------------------------------------
  # The niri layer's evenSplit ported to mango's scroller: same intent, same
  # orientation-awareness, different vocabulary. See ../niri/niri.nix for the
  # reasoning; only the mango-specific parts are noted here.
  #
  # `scroller_stack` is consume *and* expel in one action — it pulls the
  # neighbour into the focused window's stack, or moves an already-stacked
  # window out into its own column — so each branch undoes the other's shape.
  # Heights need no setting: mango normalises a stack node's proportion to an
  # equal share whenever it is outside (0,1), so a fresh stack is already even.
  # Portrait is read off logical geometry, not a transform name, for the reason
  # the niri layer spells out. Floating windows have nothing to split against.
  evenSplit = pkgs.writeShellScript "mango-even-split" ''
    set -u
    mmsg=${pkgs.mango}/bin/mmsg
    jq=${pkgs.jq}/bin/jq

    # Sets: portrait, id (focused), mine (windows sharing its column), right/left
    # (the id of the nearest column that way, or 0). Columns are keyed on x —
    # every window in one shares it.
    query() {
      mon=$("$mmsg" get all-monitors | "$jq" -r '
        [.monitors[] | select(.active)] | first
        | if . == null then empty
          else "\(.name) \(if .height > .width then 1 else 0 end)" end')
      [ -n "$mon" ] || return 1
      # shellcheck disable=SC2086
      set -- $mon
      name=$1
      portrait=$2

      facts=$("$mmsg" get all-clients | "$jq" -r --arg m "$name" '
        [.clients[] | select(.monitor == $m and .is_visible and (.is_floating | not))] as $t
        | ([$t[] | select(.is_focused)] | first) as $f
        | if $f == null then empty
          else
            "\($f.id)"
            + " \([$t[] | select(.x == $f.x)] | length)"
            + " \(([$t[] | select(.x > $f.x)] | sort_by(.x) | first | .id) // 0)"
            + " \(([$t[] | select(.x < $f.x)] | sort_by(-.x) | first | .id) // 0)"
          end')
      [ -n "$facts" ] || return 1
      # shellcheck disable=SC2086
      set -- $facts
      id=$1
      mine=$2
      right=$3
      left=$4
    }

    query || exit 0

    if [ "$portrait" = 1 ]; then
      if [ "$mine" -lt 2 ]; then
        if [ "$right" != 0 ]; then
          "$mmsg" dispatch scroller_stack,right
        elif [ "$left" != 0 ]; then
          "$mmsg" dispatch scroller_stack,left
        else
          exit 0 # sole window on the tag — nothing to split with
        fi
      fi
      "$mmsg" dispatch set_proportion,1.0
      exit 0
    fi

    # Landscape. A stacked window comes out into its own column first, which
    # changes the layout under us, so re-read it.
    if [ "$mine" -gt 1 ]; then
      "$mmsg" dispatch scroller_stack,right
      query || exit 0
    fi

    if [ "$right" != 0 ]; then
      neighbour=$right
    elif [ "$left" != 0 ]; then
      neighbour=$left
    else
      exit 0
    fi
    "$mmsg" dispatch set_proportion,0.5 client,"$id"
    "$mmsg" dispatch set_proportion,0.5 client,"$neighbour"
  '';

  # mango is tag-based (a dwl inheritance): unlike niri's dynamic per-output
  # workspaces the ten tags always exist, a window can be on several at once,
  # and an empty tag doesn't disappear. Ten, so Mod+1..0 matches niri.
  tagCount = 10;
  tagRules = map (i: "id:${toString i},layout_name:scroller") (lib.range 1 tagCount);

  sessionStart = let
    s = config.wayland.windowManager.mango.systemd;
  in
    pkgs.writeShellScript "mango-session-start" ''
      ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd ${lib.concatStringsSep " " s.variables}
      ${lib.concatStringsSep "\n" s.extraCommands}
    '';
in {
  config = lib.mkIf (cfg.enable && cfg.mango.enable) {
    # mango re-reads config.conf only when told to, and the file is a store
    # symlink activation swaps rather than edits in place — so poke it once the
    # new generation is linked and `nh home switch` alone applies a config edit.
    # `|| true` because this also runs from the niri session, from a TTY, and on
    # a first activation with no compositor, where mmsg must not fail the switch.
    home.activation.reloadMango = lib.hm.dag.entryAfter ["linkGeneration"] ''
      run ${pkgs.mango}/bin/mmsg dispatch reload_config > /dev/null 2>&1 || true
    '';

    wayland.windowManager.mango = {
      enable = true;

      # Pinned to the same derivation the system session runs and swayidle calls
      # `mmsg` from. mango's IPC socket is versionless, so a mismatch fails at
      # runtime rather than at build — the bug class the niri layer describes.
      package = pkgs.mango;

      # Deliberately left EMPTY, unlike before: the module appends a hard-coded
      # `exec-once=` line when this is set, a spelling mango's snake_case parser
      # now rejects, so `mango -p` fails the build. The activation it used to
      # carry is `exec_once` below instead. Go back to autostart_sh once
      # upstream's nix/hm-modules.nix writes `exec_once`.
      autostart_sh = "";

      settings = {
        # The session's ignition: imports the environment into systemd/D-Bus and
        # starts mango-session.target. Without it graphical-session.target never
        # starts and the whole rest of the rice silently never launches. Built
        # from the module's own `systemd.*` options, which is what it would have
        # prepended to autostart.sh. Nothing else belongs here: Noctalia is a
        # supervised user service, and the scratchpads launch lazily on first
        # toggle rather than being spawned-and-hidden as under niri.
        exec_once = "${sessionStart}";

        # --- Session environment ------------------------------------------
        # Mirrors the niri layer's block. XDG_CURRENT_DESKTOP is the one value
        # that must differ: portals pick a backend by it, and Noctalia
        # identifies the compositor by it when the signature isn't visible.
        env = [
          "CLUTTER_BACKEND,wayland"
          "GDK_BACKEND,wayland,x11"
          "MOZ_ENABLE_WAYLAND,1"
          "NIXOS_OZONE_WL,1"
          "QT_QPA_PLATFORM,wayland"
          "QT_WAYLAND_DISABLE_WINDOWDECORATION,1"
          "QT_QPA_PLATFORMTHEME,qt5ct"
          "ELECTRON_OZONE_PLATFORM_HINT,wayland"
          "XDG_SESSION_TYPE,wayland"
          "XDG_CURRENT_DESKTOP,mango"
          # Not `login`, which refuses an unprivileged caller. Defined in
          # ../../system.nix; set per session, hence in both layers.
          "NOCTALIA_PAM_SERVICE,noctalia"
        ];

        # --- Tags and layout ----------------------------------------------
        tag_num = tagCount;
        tag_rule = tagRules;

        # Tuned to match niri's `default-column-width.proportion = 1.0`: one
        # full-width column at a time. structs is the sliver mango reserves to
        # reveal the neighbour; niri reveals nothing at 1.0, so it goes to 0.
        scroller_default_proportion = 1.0;
        scroller_structs = 0;
        scroller_proportion_preset = "0.5,0.8,1.0";

        # --- The look: xsetroot, circa 2000 --------------------------------
        # mango is where the rice deliberately parts from niri: the X desktop
        # of a 2000 nerd, fvwm2 on a darkslategrey root. Windows butt against
        # each other and the screen edge, every window has a frame and a title
        # bar, nothing casts a shadow and nothing eases in. The chrome's
        # colours are rgb.txt names (../../rgb-txt.nix), not ember's; the apps
        # inside the frames keep ember. niri keeps the modern look.

        # --- Dimensions ----------------------------------------------------
        # No gaps: they are a 2010s invention. 3px, a frame you can see.
        border_px = 3;
        gap_inner_horizontal = 0;
        gap_inner_vertical = 0;
        gap_outer_horizontal = 0;
        gap_outer_vertical = 0;
        # Square, derived from the bar's edge treatment exactly as niri's
        # geometry-corner-radius is — see "bar" in CONTEXT.md.
        border_radius = 0;
        smart_gaps = 0;

        # --- Title bars ----------------------------------------------------
        # mango's group bar (the tab strip it draws over a window group) shown
        # on every window, which makes it the twm/fvwm title bar. Same colour
        # as the frame and no border of its own, so frame and title read as
        # one decoration. Focused is midnightblue with white text, the old X
        # active title; it is also dim on the OLED (almost all blue subpixel),
        # which matters because a full-width column's title sits in the same
        # place all day (ADR 0009). Unfocused is grey27 with buttonface text,
        # the inactive title of the period.
        #
        # Terminus, the display face (../../fonts.nix), at 12pt: the TTF is
        # traced from the bitmaps, so it lands on whole pixels only at the
        # bitmap sizes (12, 14, 16 … 32 device px), and 12pt is 16, 24 and 32
        # device px at scale 1, 1.5 and 2 — every scale in use. It has to be
        # points: mango scales text by raising pango's resolution to 96 × the
        # output scale, which pango applies to point sizes only, so "16px"
        # stayed 16 device px, half size on tempest's scale-2 panel. (Was
        # Departure Mono 22px, on its 11px grid, for the same reason.)
        # A tiled window alone on its tag has none (patched, see flake.nix):
        # it fills the screen, so its 32px go back to it. Super+Shift+W hides
        # them all. No close button: mango draws it as a
        # round macOS dot, and has no maximize button to pair it with.
        always_show_group_bar = 1;
        group_bar_height = 32;
        group_bar_decorate_font_desc = "Terminus (TTF) Bold 12";
        group_bar_decorate_fg_color = colour "ff" x.buttonface;
        group_bar_decorate_bg_color = colour "ff" x.grey27;
        group_bar_decorate_focus_fg_color = colour "ff" x.white;
        group_bar_decorate_focus_bg_color = colour "ff" x.midnightblue;
        group_bar_decorate_border_width = 0;
        group_bar_decorate_corner_radius = 0;
        group_bar_decorate_padding_x = 8;
        group_bar_decorate_padding_y = 0;

        # --- Effects -------------------------------------------------------
        # None: no compositing manager in 2000, so no blur and no shadows.
        blur = 0;
        shadows = 0;
        focused_opacity = 1.0;
        unfocused_opacity = 1.0;

        # --- Colours -------------------------------------------------------
        # rgb.txt names, matching the title bars above. Noctalia ships its own
        # mango colour template — leave it OFF, it would write into
        # ~/.config/mango, which HM owns as a read-only store symlink.
        #
        # urgent_color through split_color are ALSO border colours (mango swaps
        # the border while a window is in that state), so they are dark shades
        # like the frame, amber for urgent the one exception: nothing bright on
        # orchid's OLED (the TRIED AND REJECTED note in ../niri/niri.nix).
        focus_color = colour "ff" x.midnightblue;
        border_color = colour "ff" x.grey27;
        # The X root: what shows before noctalia draws, or if it dies. Same
        # colour as the wallpaper (../../wallpaper/default.nix).
        root_color = colour "ff" x.darkslategrey;
        urgent_color = colour "ff" x.amber;
        scratchpad_color = colour "ff" x.darkslateblue;
        global_color = colour "ff" x.darkolivegreen;
        overlay_color = colour "ff" x.darkcyan;
        # Same as focus_color: a maximized window keeps the ordinary frame.
        maximized_screen_color = colour "ff" x.midnightblue;
        split_color = colour "ff" x.darkgoldenrod;
        drop_color = colour "80" x.darkgoldenrod;

        # --- Animations ----------------------------------------------------
        # Off: in 2000 a window was simply there, and a tag switch was a
        # repaint. (Were niri's speed, mango's defaults times ~0.7.)
        animations = 0;

        # --- Focus and pointer ---------------------------------------------
        sloppy_focus = 1; # niri: input.focus-follows-mouse
        warp_cursor = 0; # niri does not warp the pointer on keyboard focus
        enable_hotarea = 0; # niri: gestures.hot-corners.enable = false
        # An xdg-activation request (a link opened, a notification clicked, a
        # chat pinging) would otherwise jump to the window's tag and steal
        # focus; at 0 mango just marks it urgent (urgent_color border) instead.
        focus_on_activate = 0;

        # --- Cursor ----------------------------------------------------------
        # DERIVED from stylix.cursor, the root both layers follow: it has to
        # match or the pointer changes appearance depending on which surface it
        # is over. Unset, wlroots falls back to the X11 core cursor.
        cursor_theme = config.stylix.cursor.name;
        cursor_size = config.stylix.cursor.size;

        # --- Input ----------------------------------------------------------
        xkb_rules_layout = "us";
        xkb_rules_variant = "intl";
        tap_to_click = 1;
        trackpad_natural_scrolling = 1;
        trackpad_accel_speed = 0.3;
        trackpad_scroll_factor = 0.4;
        mouse_natural_scrolling = 0;
        mouse_accel_speed = -0.4;

        window_rule = windowRules;

        # --- Keybindings ----------------------------------------------------
        # Same keys as the niri layer wherever the action exists on both sides.
        # docs/mango-vs-niri.md has the full mapping and the three binds with no
        # mango counterpart (Mod+O and the two brightness keys).
        bind =
          [
            # Terminal, launcher, apps
            "SUPER,Return,spawn,${kitty}"
            (
              if cfg.shell == "dms"
              then "SUPER,space,spawn,dms ipc call spotlight toggle"
              else "SUPER,space,spawn,noctalia msg panel-toggle launcher"
            )
            "SUPER,b,spawn,${pkgs.blueman}/bin/blueman-manager"
            "SUPER,p,spawn,${pkgs.pavucontrol}/bin/pavucontrol"
            "SUPER,n,spawn,${pkgs.kdePackages.dolphin}/bin/dolphin"
            "SUPER,l,spawn,${pkgs.systemd}/bin/loginctl lock-session"
            "SUPER+SHIFT,b,spawn,${pkgs.helium}/bin/helium"
            "SUPER,y,spawn,${playClipboard}"
            # Back to the terminal of the Claude session that notified last.
            "SUPER,c,spawn,claude-notify focus"
            # Instrument panel — see ../../sitrep-hud.nix.
            "SUPER,i,spawn,${sitrepHud}"
            # Keyboard pointer — see ../../kbptr.nix.
            "SUPER,k,spawn,${pkgs.wl-kbptr}/bin/wl-kbptr"
            "SUPER+SHIFT,k,spawn,wl-kbptr-detect"
            "SUPER,g,spawn,${evenSplit}"

            # Format: appid,title,command — `none` for whichever field isn't
            # matched on. mango launches the command itself on first use and
            # toggles thereafter, so nothing is spawned-and-hidden at startup.
            "SUPER,t,toggle_named_scratchpad,org.telegram.desktop,none,telegram-sandboxed"
            "SUPER+SHIFT,Return,toggle_named_scratchpad,scratchpad-terminal,none,${kitty} --class scratchpad-terminal"
            "SUPER+SHIFT,t,toggle_scratchpad"

            # Window management
            "SUPER,q,killclient"
            "SUPER,f,togglefullscreen"
            "SUPER,m,togglemaximizescreen"
            "SUPER+SHIFT,w,togglegroupbar"
            "SUPER+SHIFT,space,centerwin"
            "SUPER,e,toggleoverview"
            "SUPER+SHIFT,e,quit"

            # Focus and move. Left/right walk the scroller strip; up/down walk the
            # stack inside a column, which is what niri's focus-window-up/down do.
            "SUPER,Left,focusdir,left"
            "SUPER,Right,focusdir,right"
            "SUPER,Up,focusdir,up"
            "SUPER,Down,focusdir,down"
            "SUPER+SHIFT,Left,exchange_client,left"
            "SUPER+SHIFT,Right,exchange_client,right"
            "SUPER+SHIFT,Up,exchange_client,up"
            "SUPER+SHIFT,Down,exchange_client,down"

            # Same convention as the tag keys: CTRL picks the monitor axis,
            # SHIFT carries the window along. focusdir/exchange_client stop at
            # the output edge, so without these a window can never leave the
            # display it opened on.
            "SUPER+CTRL,Left,focusmon,left"
            "SUPER+CTRL,Right,focusmon,right"
            "SUPER+CTRL+SHIFT,Left,tagmon,left"
            "SUPER+CTRL+SHIFT,Right,tagmon,right"

            # Screenshots
            "SUPER+SHIFT,s,spawn,${screenshot} region"
            "SUPER+SHIFT,d,spawn,${screenshot} screen"

            # Media and volume
            "NONE,XF86AudioRaiseVolume,spawn,${pkgs.pamixer}/bin/pamixer -i 5"
            "NONE,XF86AudioLowerVolume,spawn,${pkgs.pamixer}/bin/pamixer -d 5"
            "NONE,XF86AudioMute,spawn,${pkgs.pamixer}/bin/pamixer --toggle-mute"
            "NONE,XF86AudioPlay,spawn,${pkgs.playerctl}/bin/playerctl play-pause"
            "NONE,XF86AudioNext,spawn,${pkgs.playerctl}/bin/playerctl next"
            "NONE,XF86AudioPrev,spawn,${pkgs.playerctl}/bin/playerctl previous"
          ]
          # Mod+1..0 views a tag, Mod+Shift+1..0 sends the window to it — the same
          # ten keys niri binds to focus-workspace / move-window-to-workspace. `0`
          # is tag 10, which is why tag_num is 10 and not the mango default of 9.
          ++ lib.concatMap
          (i: let
            key =
              if i == 10
              then "0"
              else toString i;
          in [
            "SUPER,${key},view,${toString i}"
            "SUPER+SHIFT,${key},tag,${toString i}"
          ])
          (lib.range 1 tagCount);

        # --- Mouse ------------------------------------------------------------
        # The module emits only what is declared, so with no mousebind lines the
        # pointer couldn't move a window at all. A dropped drag is what crosses
        # outputs: on release mango re-homes the window to the monitor under the
        # cursor. Same chords as upstream's defaults, MINUS its bare
        # `NONE,btn_middle,togglemaximizescreen` — a modifier-less mousebind
        # still matches for the middle button, and a matched bind returns before
        # notifying the client, so the press never arrives: no paste, no
        # close-tab, just the window flipping maximize. Middle click belongs to
        # the app, and niri binds nothing to it either.
        mousebind = [
          "SUPER,btn_left,moveresize,curmove"
          "SUPER,btn_right,moveresize,curresize"
        ];
      };
    };
  };
}
