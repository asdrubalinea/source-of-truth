{pkgs, ...}: {
  users.users.irene = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "networkmanager"
      "docker"
      "kvm"
      "i2c"
      # Access the RTL-SDR dongle without root (udev marks it GROUP=plugdev,
      # MODE=0660; see hardware/rtl-sdr.nix).
      "plugdev"
      # Read system-unit journals unprivileged, e.g. `journalctl -xeu
      # borgbackup-job-…` when a backup notification says a leg failed.
      "systemd-journal"
      # Capture packets without root. The group is created by
      # programs.wireshark (system/environment.nix), which setcap-wraps dumpcap
      # for its members.
      "wireshark"
    ];

    hashedPassword = (import ../../../passwords).password;
    shell = pkgs.fish;

    openssh.authorizedKeys.keys = import ../../../pubkeys/irene.nix;
  };
}
