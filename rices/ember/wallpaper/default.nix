{
  config,
  lib,
  pkgs,
  ...
}: let
  # The X root as `xsetroot -solid darkslategrey` left it: no picture at all.
  # The default ground (../noctalia.nix). Tiny, because noctalia fits it to each
  # panel and paints the rest in fill_color, which is the same colour. A
  # uniform field wears the OLED evenly; at mean gray 0.27 it sits outside the
  # oled/ pool. (Replaced the generated HUD bezel, base00 with brackets, edge
  # ticks and a base09 reticle, in git history before 2026-12-10.)
  xsetroot = let
    x = import ../rgb-txt.nix;
  in
    pkgs.runCommand "xsetroot-darkslategrey.png" {
      nativeBuildInputs = [pkgs.imagemagick];
    } ''
      magick -size 64x64 xc:'#${x.darkslategrey}' -define png:color-type=2 "$out"
    '';
in
  # Wallpaper is drawn by Noctalia (../noctalia.nix), not awww. This module only
  # seeds images into its picker directory so a fresh machine comes up with one.
  # The directory stays writable: `recursive = true` links the files, not the
  # directory, so oled/ accepts hand-dropped images too.
  #
  # oled/ is the rotation pool, so nothing lands there that would sit at high
  # average picture level. Everything in it measured under 0.08 mean gray (via
  # `magick <f> -colorspace Gray -resize 400x400 -format "%[fx:mean]"`) except
  # kawaii-cat-girl at 0.24 — they came off wallhaven filtered
  # `colors=000000 atleast=3840x2160` and then measured, since the colour filter
  # alone only means "black is in the palette" (~1 in 10 hits cleared the bar).
  # Each filename's id suffix is the wallhaven id, so a file traces back to
  # https://wallhaven.cc/w/<id>. The xsetroot root is what noctalia boots
  # into; the flat directory keeps the bright ones (mean 0.47–0.66) for manual
  # picking, which is fine for an hour and not for an all-day rotation.
  lib.mkIf config.rices.ember.enable {
    home.file."Pictures/Wallpapers/oled" = {
      source = ./oled;
      recursive = true;
    };

    home.file."Pictures/Wallpapers/xsetroot-darkslategrey.png".source = xsetroot;

    home.file."Pictures/Wallpapers/boeing-747.jpg".source = ./boeing-747.jpg;
    home.file."Pictures/Wallpapers/wallhaven_yqmelx.jpg".source = ./wallhaven_yqmelx.jpg;
    home.file."Pictures/Wallpapers/vintage-car-gta-6-3840x2160-26771.jpg".source = ./vintage-car-gta-6-3840x2160-26771.jpg;
    home.file."Pictures/Wallpapers/Jason_Lucia_Lock_And_Load_landscape.jpg".source = ./Jason_Lucia_Lock_And_Load_landscape.jpg;
    home.file."Pictures/Wallpapers/Vice_City_Postcard_landscape.jpg".source = ./Vice_City_Postcard_landscape.jpg;
  }
