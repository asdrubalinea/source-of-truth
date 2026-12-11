{pkgs, ...}: {
  # Frecency-ranked directory jumping. Enabled as a program rather than
  # dropped into desktop/home-packages.nix because the binary does nothing
  # without the shell hook that records every visit — same reasoning as the
  # nix-index and starship integrations in homes/tempest/default.nix.
  programs.zoxide = {
    enable = true;
    enableFishIntegration = true;
    # Shadow cd with zoxide: plain `cd <fragment>` jumps by frecency, `cdi`
    # picks interactively. `builtin cd` still reaches the real one.
    options = ["--cmd" "cd"];
  };

  # fzf and direnv were installed (desktop/cli-packages.nix) but never hooked
  # into fish. fzf's hook gives Ctrl-R fuzzy history, Ctrl-T file picker and
  # Alt-C fuzzy cd; direnv's loads a project's .envrc / `use flake` on cd,
  # with nix-direnv caching the devshell so re-entry is instant.
  programs.fzf.enable = true;
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    # Just "loading .envrc", not the full +VAR -VAR list on every cd.
    config.global.hide_env_diff = true;
  };
  # Enabled as a program only so stylix's bat target can theme it (ember
  # instead of bat's stock Monokai); `cat` is aliased to it in ./aliases.nix.
  programs.bat.enable = true;

  programs.fish = {
    enable = true;

    # fish 4.8.0 (nixpkgs-home) dropped share/fish/tools/, so the man-page
    # completion generator create_manpage_completions.py is gone — but the
    # pinned home-manager still calls it unconditionally (programs/fish.nix:670),
    # breaking every <pkg>-fish-completions build. Disable the man-page-derived
    # completions; fish's built-in + package-shipped completions remain. Revisit
    # (drop this line) once home-manager guards the missing script.
    generateCompletions = false;

    shellAliases = import ./aliases.nix {inherit pkgs;};

    shellAbbrs = {};

    # No greeting in every new terminal. A login shell (ssh in, a TTY) gets
    # the first line of OpenBSD's motd instead, with NixOS in its place:
    # `NixOS 26.05 (6.18.66) #orchid`.
    functions.fish_greeting = ''
      status is-login; or return
      set -l v (string replace -rf '^VERSION_ID="?([^"]*)"?$' '$1' </etc/os-release)
      printf 'NixOS %s (%s) #%s\n\n' $v (uname -r) (uname -n)
    '';

    plugins = [
      {
        name = "grc";
        src = pkgs.fishPlugins.grc.src;
      }
    ];
  };
}
