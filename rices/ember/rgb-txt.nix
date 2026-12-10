# The 2000 chrome's palette: mango's frames and title bars, the bar, the root.
# Named from X11's rgb.txt, as a .fvwm2rc or .Xdefaults named them, and NOT
# from the ember scheme — the chrome is a period piece, the apps stay ember
# (CONTEXT.md: "glance palette"). Hex without '#', like stylix's colours, so
# each caller adds its own prefix or alpha.
{
  darkslategrey = "2f4f4f"; # the root: xsetroot -solid darkslategrey
  midnightblue = "191970"; # focused frame and title
  white = "ffffff"; # focused title text
  black = "000000"; # bevel shadow, LCD ground
  grey10 = "1a1a1a"; # unfocused frame and title
  grey15 = "262626"; # mango's taskbar
  grey20 = "333333"; # raised buttons
  grey35 = "595959"; # bevel highlight
  grey40 = "666666"; # box outlines, empty tags
  grey50 = "7f7f7f"; # labels, unfocused title text
  grey75 = "bfbfbf"; # button text
  lightseagreen = "20b2aa"; # the dockapp LCD
  firebrick = "b22222"; # urgent
  darkslateblue = "483d8b"; # scratchpad
  darkolivegreen = "556b2f"; # global (sticky)
  darkcyan = "008b8b"; # overlay
  darkgoldenrod = "b8860b"; # split and drop
}
