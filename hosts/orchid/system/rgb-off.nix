{pkgs, ...}: {
  # OpenRGB drives the board's underglow, the 9070 XT Gaming OC's strip and the
  # Corsair Vengeance RGB DIMMs. The udev rules let irene run the GUI as well.
  environment.systemPackages = [pkgs.openrgb];
  services.udev.packages = [pkgs.openrgb];
  # SMBus for the DIMMs and the board, loaded in sysinit so it is up before rgb-off.
  boot.kernelModules = ["i2c-piix4"];

  # Every LED off at boot, then exit: no OpenRGB server, since the 9070 XT
  # leaves amdgpu for the passthrough VMs. The GPU and the DIMMs have no "Off"
  # mode, so it is "Direct" in black; an ASRock controller without "Direct"
  # falls back to its first mode, which is "Off".
  systemd.services.rgb-off = {
    description = "Turn off every RGB LED";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RuntimeDirectory = "openrgb";
      ExecStart = "${pkgs.openrgb}/bin/openrgb --noautoconnect --config /run/openrgb --mode direct --color 000000";
    };
  };

  # Then the DIMMs, the GPU and the board light up in the trans flag (rgb-heat.py; its
  # heat scale is one constant away); anything else stays off.
  systemd.services.rgb-heat = {
    description = "Colour the LEDs (trans flag, or by system temperature)";
    wantedBy = ["multi-user.target"];
    after = ["rgb-off.service"];
    serviceConfig = {
      RuntimeDirectory = "rgb-heat";
      ExecStart = "${pkgs.python3}/bin/python3 ${./rgb-heat.py} ${pkgs.openrgb}/bin/openrgb";
      Restart = "on-failure";
      RestartSec = 30;
    };
  };
}
