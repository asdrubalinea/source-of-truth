# Machine policy: the desk light strip sleeps and wakes with the monitors.
#
# `lights` drives a Tapo L930 taped around this desk's perimeter. That is a fact
# about one desk, not about the desktop, so it lives here rather than in
# rices/ember — the rice knows no hostnames and owns no furniture that only
# exists in this room. `services.swayidle.timeouts` is a list option, so this
# entry MERGES with the rice's own and it stays unaware a light is listening.
#
# Credentials are out of band per the repo's convention: TAPO_USERNAME /
# TAPO_PASSWORD / TAPO_IP in ~/.config/lights/env, the fixed path connect()
# reads (a user service has no working directory to find a .env in).
{
  inputs,
  pkgs,
  ...
}: let
  lights = pkgs.callPackage "${inputs.lights}/package.nix" {};

  # Absolute store path, as every swayidle command here must be. The bound is
  # the part the compositor-local commands don't need: the strip is a wifi
  # device across a router and swayidle runs commands synchronously, so an
  # unreachable plug would wedge the idle daemon — and the monitors with it —
  # for the whole TCP handshake. `|| true` so a strip off at the wall isn't an
  # error on every idle. The bound is per caller: the before-sleep hook gets a
  # tighter one, since it holds up a suspend.
  lights-cmd = seconds: cmd: "${pkgs.coreutils}/bin/timeout ${toString seconds} ${lights}/bin/${cmd} || true";

  # Playing on the PS5 (ps5-audio's loopback unit up) is sitting at the desk with
  # no keyboard input, so the idle timers fire; the lights stay on then. Checked
  # when the timer fires: starting or stopping ps5-audio mid-idle changes nothing
  # until the next idle.
  unless-ps5 = cmd: "${pkgs.systemd}/bin/systemctl --user --quiet is-active ps5-audio || ${cmd}";
in {
  home.packages = [lights];

  # The strip's default look: Miku teal (#39C5BB, hue 176 / saturation 71), the
  # same colour as the case LEDs at idle (hosts/orchid/system/rgb-heat.py), on
  # lights' calibrated base, dim at the front and full at the back. `vice static`
  # is the Vice City sunset held as one frame, if that look is wanted back.
  systemd.user.services.lights-miku = {
    Unit = {
      Description = "Miku teal on the desk light strip";
      After = ["graphical-session.target"];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "-${pkgs.coreutils}/bin/timeout 15 ${lights}/bin/lights 176 71"; # `-`: a strip off at the wall is not a failed login
    };
    Install.WantedBy = ["graphical-session.target"];
  };

  # The same 120s as the rice's panels-off timer, so the desk goes dark with the
  # screens and comes back with them, back in Miku teal.
  services.swayidle.timeouts = [
    {
      timeout = 120;
      command = unless-ps5 (lights-cmd 15 "lights off");
      resumeCommand = lights-cmd 15 "lights 176 71";
    }
    {
      # The case LEDs follow: the root rgb-heat service turns them black while
      # this file exists (hosts/orchid/system/rgb-heat.py).
      timeout = 120;
      command = unless-ps5 "${pkgs.coreutils}/bin/touch $XDG_RUNTIME_DIR/case-leds-off";
      resumeCommand = "${pkgs.coreutils}/bin/rm -f $XDG_RUNTIME_DIR/case-leds-off";
    }
  ];

  # Off on the way into a manual suspend too (orchid has no battery, so idle
  # never suspends it). Runs inside swayidle's sleep inhibitor, so 5s: past
  # logind's InhibitDelayMaxSec it suspends regardless. Coming back is left to
  # the resumeCommand above, which only runs if the 120s timer had fired.
  rices.ember.beforeSleepCommands = [(lights-cmd 5 "lights off")];
}
