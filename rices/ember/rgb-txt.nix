# The 2000 chrome's palette: mango's frames and title bars, the bars, the root.
# Named from X11's rgb.txt where a name exists, as a .fvwm2rc or .Xdefaults
# named them, and NOT from the ember scheme — the chrome is a period piece, the
# apps stay ember (CONTEXT.md: "glance palette"). The last three have no
# rgb.txt name. Hex without '#', like stylix's colours, so each caller adds its
# own prefix or alpha.
{
  darkslategrey = "2f4f4f"; # the root: xsetroot -solid darkslategrey
  midnightblue = "191970"; # focused frame and title, pressed buttons
  white = "ffffff"; # focused title text
  black = "000000"; # bevel shadow, LCD ground
  grey19 = "303030"; # panels and button faces
  grey27 = "454545"; # unfocused frame and title, unlit meter segments
  grey50 = "7f7f7f"; # readout labels, empty tags
  grey52 = "858585"; # bevel highlight, etched separators
  darkslateblue = "483d8b"; # scratchpad
  darkolivegreen = "556b2f"; # global (sticky)
  darkcyan = "008b8b"; # overlay
  darkgoldenrod = "b8860b"; # split and drop

  buttonface = "d4d0c8"; # text: Windows 2000's ButtonFace, the era's light grey
  lcd = "60b89a"; # readout values, lit meter segments
  amber = "c8a05a"; # warnings: urgent windows and tags
}
