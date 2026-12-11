# starship prompt, shared by the tempest and orchid homes. Managed via HM
# (enableFishIntegration handles the fish hook) rather than a manual
# `starship init` in misc/fish.nix, which double-initialised it on hosts that
# also enabled programs.starship.
{config, ...}: let
  starship = "${config.programs.starship.package}/bin/starship";
in {
  programs.starship = {
    enable = true;
    enableFishIntegration = true;
    # Once Enter is pressed, the prompt collapses to the shorter line the
    # transient functions below draw, so scrollback is commands, not prompts.
    enableTransience = true;
    # ksh's prompt, as OpenBSD's shell draws it: `orchid:~/src (master)$ `.
    # No glyphs; colour by ANSI name, so the palette is the terminal's. `\(`
    # and `\$` are
    # starship's escapes: unescaped, `(…)` is a conditional group and
    # `$` starts a variable.
    settings = {
      add_newline = false;
      # The hostname always, not only over ssh: with two machines running the
      # same shell config, it's the one way to tell them apart at a glance.
      format = "$hostname:$directory$git_branch$git_state$nix_shell$character";
      hostname = {
        ssh_only = false;
        format = "[$hostname]($style)";
        style = "bold green";
      };
      # The whole path, as ksh's \w prints it, not starship's last-three.
      directory = {
        format = "[$path]($style)[$read_only]($read_only_style)";
        style = "bold blue";
        truncation_length = 99;
        truncate_to_repo = false;
        read_only = " (ro)";
      };
      git_branch = {
        format = " [\\($branch\\)]($style)";
        style = "purple"; # starship's name for ANSI magenta
      };
      git_state.format = " [\\($state $progress_current/$progress_total\\)]($style)";
      nix_shell = {
        format = " [\\(nix\\)]($style)";
        style = "cyan";
      };
      character = {
        format = "$symbol ";
        success_symbol = "[\\$](bold)";
        error_symbol = "[\\$](bold red)";
      };

      # The right prompt is a readout column: flush-right, glanced at, never
      # read as prose. Both modules are off by default in starship — `status`
      # prints only when non-zero, which is the point (a failure that scrolled
      # off is otherwise invisible), and `time` makes scrollback answer "when
      # did this run", including in a log paste. On tempest it isn't redundant
      # with the bar's clock either, because the bar auto-hides for burn-in
      # (ADR 0009).
      #
      # Styles are ANSI names, never hexes: the palette is the terminal's
      # (ember's on tempest, the client's over ssh to orchid).
      right_format = "$status$time";
      status = {
        disabled = false;
        format = "[$status]($style) ";
        style = "red";
      };
      time = {
        disabled = false;
        format = "[$time]($style)";
        time_format = "%H:%M:%S";
        style = "bright-black";
      };
    };
  };

  # What a finished prompt collapses to: `~/src$ cmd` on the left, status and
  # time on the right, so scrollback still answers "did it fail" and "when". The time is now the
  # moment Enter was pressed, not when the prompt was drawn. $argv is the
  # --status/--terminal-width/… set starship's fish hook passes in.
  programs.fish.functions = {
    starship_transient_prompt_func = "${starship} module directory $argv; ${starship} module character $argv";
    starship_transient_rprompt_func = "${starship} module status $argv; ${starship} module time $argv";
  };
}
