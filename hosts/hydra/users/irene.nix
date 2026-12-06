{pkgs, ...}: {
  users = {
    mutableUsers = false;

    users.root.hashedPassword = (import ../../../passwords).password;

    users.irene = {
      isNormalUser = true;
      extraGroups = ["wheel"];
      hashedPassword = (import ../../../passwords).password;
      shell = pkgs.fish;

      openssh.authorizedKeys.keys = import ../../../pubkeys/irene.nix;
    };
  };
}
