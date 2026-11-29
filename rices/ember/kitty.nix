{
  config,
  lib,
  ...
}:
lib.mkIf config.rices.ember.enable {
  programs.kitty = {
    enable = true;
    settings = {
      # Fonts and colors both come from stylix's kitty target (see stylix.nix):
      # it sets programs.kitty.font from stylix fonts and appends the base16
      # color include to kitty.conf. This module only sets behaviour.

      # -1 disables the config-reload watcher entirely (both the inotify watch
      # AND SIGUSR1 reload). Colors are build-time static now — nothing pushes
      # runtime config changes — so the watcher is pure downside: it watches
      # kitty.conf's realpath parent (/nix/store) *recursively* (~470k watches),
      # which exhausted fs.inotify.max_user_watches and broke Vite/yarn (ENOSPC).
      auto_reload_config = -1;

      dynamic_title = true;
      term = "xterm-256color";
      # Block, not beam. A beam is the GUI-text-field cursor; a block is the one
      # a terminal has always had, and it is the only shape that shows you which
      # CELL you are on rather than which gap between cells. Blinking stays off
      # (interval 0). cursor_beam_thickness went with the beam.
      cursor_shape = "block";
      cursor_blink_interval = 0;
      cursor_stop_blinking_after = 0;
      cursor_unfocused_hollow = true;
      # 12, matching wezterm/alacritty/konsole — see ./wezterm.nix for
      # why, and why all four move together.
      window_padding_width = 12;
      initial_window_width = "160c";
      initial_window_height = "48c";
      scrollback_lines = 100000;
      wheel_scroll_multiplier = 10;
      # Touchpad (high-precision) scroll, on top of the compositor's own
      # scroll factor. Lower = slower.
      touch_scroll_multiplier = "1.0";
      # Both compositors tile and draw borders; no client-side titlebar.
      hide_window_decorations = true;
      enable_audio_bell = false;

      # A fading trail when the cursor jumps 2+ cells (a search hit, a pane
      # switch), so the eye can follow where it went; typing never triggers
      # it, and it is lit only while moving. kitty-only: the other three
      # terminals have no equivalent.
      cursor_trail = 3;
      cursor_trail_decay = "0.1 0.4";
      cursor_trail_start_threshold = 2;

      # The tab bar, ported from ./wezterm.nix: " 3 title ● " as text on the
      # buffer's ground, focus carried by text value (colours in extraConfig).
      tab_bar_style = "separator";
      tab_separator = ''""'';
      tab_title_template = ''" {index} {title}{activity_symbol} "'';
      tab_activity_symbol = ''" ●"'';
      tab_title_max_length = 32;
      active_tab_font_style = "normal";
    };
    # stylix's palette gives inactive tabs a base01 fill (under the
    # discrimination floor, so lit pixels that say nothing) and base04 text,
    # which is 1.6:1 from the active tab's base05: the focused tab could not
    # be picked out. Same fix as wezterm's: every fill is base00, inactive text
    # base03. mkAfter so it lands after stylix's include, which would win.
    extraConfig = lib.mkAfter (with config.lib.stylix.colors.withHashtag; ''
      tab_bar_background ${base00}
      active_tab_background ${base00}
      active_tab_foreground ${base05}
      inactive_tab_background ${base00}
      inactive_tab_foreground ${base03}
    '');
    # Carried over from ./wezterm.nix: ALT+<digit> / ALT+Tab for tabs (Super
    # belongs to the compositor, bare CTRL+letters to tmux), and Ctrl/Super+
    # Backspace as ESC+^H, which prompt_toolkit TUIs read as delete-word.
    keybindings =
      {
        "alt+tab" = "goto_tab -1";
        "alt+0" = "goto_tab 999";
        "ctrl+backspace" = "send_text all \\x1b\\x08";
        "super+backspace" = "send_text all \\x1b\\x08";
      }
      // lib.listToAttrs (map (i: {
        name = "alt+${toString i}";
        value = "goto_tab ${toString i}";
      }) (lib.range 1 9));
  };
}
