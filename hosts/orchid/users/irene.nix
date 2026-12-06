{pkgs, ...}: {
  users = {
    mutableUsers = false;
    extraUsers.root.hashedPassword = (import ../../../passwords).password;

    users."irene" = {
      isNormalUser = true;
      extraGroups = [
        "wheel"
        "libvirtd"
        "docker"
        "jackaudio"
        "render"
        "video"
        "i2c"
        # Read system-unit journals unprivileged, e.g. `journalctl -xeu
        # borgbackup-job-…` after a failed backup.
        "systemd-journal"
        # Capture packets without root (programs.wireshark, system/environment.nix).
        "wireshark"
        # gamemoderun switches CPU governor without a polkit prompt (system/gaming.nix).
        "gamemode"
        # Open /dev/ttyACM*/ttyUSB* (root:dialout 0660) without root, e.g. Web Serial in the browser.
        "dialout"
      ];
      hashedPassword = (import ../../../passwords).password;
      shell = pkgs.fish;

      openssh.authorizedKeys.keys =
        import ../../../pubkeys/irene.nix
        ++ [
          # The bsd vms (system/bsd-vms.nix), reaching the host over virbr0.
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAtZBsZ41dAUdVl3ww6UcXJRbu7KoBciU+Qbpe/9bKhP irene@openbsd"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKwfWZc578jqub8PriD+hXpyq48GVIDF2XXRLK9KQBJC irene@freebsd"
        ];
    };
  };
}
