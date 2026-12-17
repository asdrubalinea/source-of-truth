{
  config,
  lib,
  pkgs,
  ...
}:
lib.mkIf config.rices.ember.enable {
  # Without this kitty never saw Spleen and fell back to JuliaMono in silence:
  # the system fontconfig caches ~/.nix-profile/share/fonts by directory mtime,
  # which in the store is always 1, so the `misc/` that font.package added was
  # never scanned. This points fontconfig at the generation's own store path,
  # with a cache built alongside it.
  fonts.fontconfig.enable = true;

  programs.kitty = {
    enable = true;
    # Spleen, OpenBSD's console face (the hosts' TTYs already use it), in the
    # one terminal the compositors spawn; wezterm/alacritty/konsole keep the
    # body face. Its OTF is traced from the 16x32 bitmap, so it is crisp only
    # where the cell is 32 device pixels: 16pt at scale 1.5, which is why both
    # hosts set stylix.fonts.sizes.terminal = 16. Glyphs it lacks (⇒, emoji,
    # Nerd symbols) fall back through fontconfig to JuliaMono.
    font = {
      name = lib.mkForce "Spleen 16x32";
      package = lib.mkForce pkgs.spleen;
    };
    settings = {
      # Colors and the font size come from stylix's kitty target (see
      # stylix.nix), which also appends the base16 color include to kitty.conf.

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
