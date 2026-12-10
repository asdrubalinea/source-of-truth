{pkgs, ...}: {
  time.timeZone = "Atlantic/Canary";

  i18n.defaultLocale = "en_US.UTF-8";

  console = {
    earlySetup = true;
    # Spleen, OpenBSD's console font, at the 16x32 cell ter-132n had.
    font = "${pkgs.spleen}/share/consolefonts/spleen-16x32.psfu";
    packages = with pkgs; [spleen];
    keyMap = "us";
  };
}
