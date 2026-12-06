# starship prompt, shared by the tempest and orchid homes. Managed via HM
# (enableFishIntegration handles the fish hook) rather than a manual
# `starship init` in misc/fish.nix, which double-initialised it on hosts that
# also enabled programs.starship.
{
  config,
  lib,
  ...
}: let
  starship = "${config.programs.starship.package}/bin/starship";
in {
  programs.starship = {
    enable = true;
    enableFishIntegration = true;
    # Once Enter is pressed, the two-line prompt collapses to the one line the
    # transient functions below draw, so scrollback is commands, not prompts.
    enableTransience = true;
    settings = lib.mkMerge [
      # starship's own nerd-font-symbols preset, verbatim: each module's emoji
      # default (🦀 📦 ❄️ 🐍 🔒) becomes a one-colour Nerd Font glyph drawn in
      # the module's palette colour, instead of a full-colour emoji the palette
      # can't reach.
      (lib.importTOML ./starship-nerd-font-symbols.toml)
      {
        add_newline = false;
        # The hostname always, not only over ssh: with two machines running the
        # same shell config, it's the one way to tell them apart at a glance.
        format = "$hostname$all";
        hostname = {
          ssh_only = false;
          format = "[$hostname]($style) ";
          style = "bold green";
        };

        # The right prompt is a readout column: flush-right, glanced at, never
        # read as prose. Both modules are off by default in starship and so are
        # absent from `$all` above — `status` prints only when non-zero, which
        # is the point (a failure that scrolled off is otherwise invisible), and
        # `time` makes scrollback answer "when did this run", including in a log
        # paste. On tempest it isn't redundant with the bar's clock either,
        # because the bar auto-hides for burn-in (ADR 0009).
        #
        # Styles are ANSI names, never hexes: the palette is the terminal's
        # (ember's on tempest, the client's over ssh to orchid).
        right_format = "$status$time";
        status = {
          disabled = false;
          format = "[$status]($style) ";
          style = "bold red";
        };
        time = {
          disabled = false;
          format = "[$time]($style)";
          time_format = "%H:%M:%S";
          style = "bright-black";
        };
      }
    ];
  };

  # What a finished prompt collapses to: `source-of-truth ❯ cmd` on the left
  # (❯ red when the previous command failed), status and time on the right, so
  # scrollback still answers "did it fail" and "when". The time is now the
  # moment Enter was pressed, not when the prompt was drawn. $argv is the
  # --status/--terminal-width/… set starship's fish hook passes in.
  programs.fish.functions = {
    starship_transient_prompt_func = "${starship} module directory $argv; ${starship} module character $argv";
    starship_transient_rprompt_func = "${starship} module status $argv; ${starship} module time $argv";
  };
}
