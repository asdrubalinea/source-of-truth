# Helium, set up for a profile that roams between tempest and orchid over
# syncthing (services/syncthing.nix, docs/helium-sync.md):
#
# - `--password-store=basic`: cookies (and any saved passwords) are encrypted
#   with a key from the login keyring, which is random per machine, so a synced
#   profile would arrive with every site logged out. The basic store derives a
#   fixed key instead; on a LUKS disk, obfuscation at rest is all that's lost.
# - bin/helium is a guard script: it waits for the syncthing folder to settle
#   before starting the browser, and after the browser quits it reports when the
#   other host has received everything. The .desktop entry goes through it too.
# - WebGPU: the .deb bundles its own libvulkan.so.1, which only searches the FHS
#   ICD paths and so finds no driver on NixOS (chrome://gpu: "Extension not
#   supported: VK_KHR_surface", sites: "WebGPU adapter unavailable"). Swapping
#   in nixpkgs' loader, which knows /run/opengl-driver, plus `Vulkan` (which
#   Dawn needs for its shared-image interop) gets a hardware adapter. ANGLE
#   must go to Vulkan too: with `Vulkan` alone the compositor is Vulkan but
#   ANGLE stays GL, and decoded video frames render as a white box.
{
  lib,
  symlinkJoin,
  writeShellApplication,
  curl,
  jq,
  libnotify,
  procps,
  gnugrep,
  coreutils,
  vulkan-loader,
  helium-unwrapped,
}: let
  helium =
    (helium-unwrapped.override {
      flags = [
        "--password-store=basic"
        "--use-angle=vulkan"
        "--enable-features=Vulkan,VulkanFromANGLE,DefaultANGLEVulkan"
        # Under XDG_CURRENT_DESKTOP=KDE (orchid's Plasma) Chromium would pick its
        # Qt UI, which reads ember's AnimationDurationFactor=0 from kdeglobals as
        # "animations off": reduced motion, no smooth wheel scrolling. GTK is
        # what it already picks under niri/mango, so this changes nothing there.
        "--ui-toolkit=gtk"
      ];
    }).overrideAttrs (old: {
      postInstall =
        (old.postInstall or "")
        + ''
          ln -sf ${vulkan-loader}/lib/libvulkan.so.1 $out/opt/helium/libvulkan.so.1
        '';
    });

  guard = writeShellApplication {
    name = "helium";
    runtimeInputs = [curl jq libnotify procps gnugrep coreutils];
    text =
      ''
        HELIUM=${helium}/bin/helium
        SYNCTHING_CONFIG=/persist/syncthing-config/config.xml
        FOLDER=helium
        # Audio goes ALSA -> pipewire plugin (no libpulse), as one stream named
        # "PipeWire ALSA [helium]" that exists only while something plays. A
        # mute set on it once was saved by WirePlumber's restore-stream and
        # silenced every later stream, across restarts, with nothing visible to
        # unmute. Opt the streams out of volume/mute restore.
        export PIPEWIRE_PROPS='{ state.restore-props = false }'
      ''
      + builtins.readFile ./helium-guard.sh;
  };
in
  symlinkJoin {
    name = "helium-roaming-${helium.version}";
    paths = [helium];
    postBuild = ''
      rm $out/bin/helium
      ln -s ${guard}/bin/helium $out/bin/helium
      rm $out/share/applications/helium.desktop
      sed 's|${helium}/bin/helium|'"$out"'/bin/helium|g' \
        ${helium}/share/applications/helium.desktop \
        > $out/share/applications/helium.desktop
    '';
    passthru = {
      inherit (helium) version;
      unwrapped = helium;
    };
    meta = helium.meta // {mainProgram = "helium";};
  }
