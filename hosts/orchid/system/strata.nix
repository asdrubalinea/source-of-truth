{
  lib,
  pkgs,
  ...
}: let
  # Strata's HIP engine, built from source against this ROCm (docs/AMD_HIP.md uses a *system* ROCm >=7
  # under $ROCM_PATH; nixpkgs ships 7.2.4). This replaces the old `strata` distrobox: no podman, no
  # Ubuntu, the amdgpu userspace is Mesa under /run/opengl-driver/lib and ROCm comes straight from nix.
  rocm = pkgs.rocmPackages;
  rocmPath = pkgs.symlinkJoin {
    name = "rocm-merged-strata-7.2.4";
    paths = with rocm; [
      clr
      clr.icd
      hipcc
      hip-common
      rocm-core
      rocm-runtime
      rocm-device-libs
      rocminfo
      rocm-smi
      rocm-comgr
      hipblas
      hipblas-common
      rocblas
      hipblaslt
      rocrand
      hiprand
      rocm-cmake
      llvm.clang
      llvm.llvm
    ];
  };
  runtimeLibs = lib.makeLibraryPath (with pkgs; [
    stdenv.cc.cc.lib
    zlib
    numactl
    libdrm
    elfutils
    ncurses
    libxml2
    zstd
  ]);

  # The source checkout holds the compiled engine, the uv .venv and the generated run config; the GGUFs
  # live apart under /persist/strata/models. All of this is mutable, hand-managed state (Strata compiles
  # its own engine and fetches models), so the repo manages the *service and its ROCm env*, not Strata
  # itself.
  #
  # Recompile after every system nixpkgs bump: the engine's ELF interpreter is that build's glibc, which
  # nothing roots once the old generations are collected, and it loads this module's newer ROCm. Re-pin
  # /persist/strata/nix-hip/flake.lock to the system's nixpkgs rev, move engine/BUILD.json aside (setup
  # skips the build while it matches the source), then in /persist/strata/Strata-hip-test run:
  #   nix develop /persist/strata/nix-hip --command ./setup.sh --backend hip --no-start
  terminal = "/persist/strata/Strata-hip-test/terminal";
  config = "${terminal}/strata-iq3_s-kvstream.json"; # Qwen3.8-Flash-Next IQ3_S + KV streaming, lib_dirs = []
  port = 8080;
in {
  systemd.services.strata = {
    description = "Strata LLM server (native HIP, Qwen3.8-Flash-Next IQ3_S)";
    after = ["network.target"];
    # Not started at boot: the model locks ~47 GiB of RAM, so the desktop stays usable until wanted.
    # `systemctl start strata`. Add `wantedBy = [ "multi-user.target" ];` to bring it up on boot.
    # Only one of strata / llama-cpp can hold :8080 (system/llm.nix); start at most one.

    environment = {
      ROCM_PATH = "${rocmPath}";
      HIP_PATH = "${rocmPath}";
      HIP_PLATFORM = "amd";
      # Never set HSA_OVERRIDE_GFX_VERSION: gfx1201 is native in ROCm 7.2.4, and an empty/forced value
      # makes the HSA runtime report "no ROCm GPU visible".
      LD_LIBRARY_PATH = "/run/opengl-driver/lib:${rocmPath}/lib:${runtimeLibs}";
      PATH = lib.mkForce "${rocmPath}/bin:/run/wrappers/bin:/run/current-system/sw/bin";
    };

    serviceConfig = {
      User = "irene";
      Group = "users";
      SupplementaryGroups = ["render" "video"]; # /dev/kfd and /dev/dri/renderD*
      WorkingDirectory = terminal;
      ExecStart = "${terminal}/.venv/bin/python ${terminal}/serve/server.py --engine strata --config ${config} --port ${toString port}";
      Restart = "on-failure";
      RestartSec = 10;
      # --resident-experts mlocks the expert blob; the engine also self-nices +5.
      LimitMEMLOCK = "infinity";
      # The model load is slow (~50 s cold); don't let systemd call it a failed start.
      TimeoutStartSec = "300";
    };
    # Skip cleanly (no restart loop) if the checkout isn't built yet.
    unitConfig.ConditionPathExists = "${terminal}/engine/strata";
  };

  # Tailnet only, no auth on the server. system/llm.nix already opens this port on tailscale0; listing
  # it here too is harmless (the lists merge) and keeps the rule with the service that needs it.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [port];
}
