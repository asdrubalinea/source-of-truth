{pkgs, ...}: let
  # ---------- Thunderbolt dock: tear down around s2idle, don't repair on resume ----------
  # Suspending with the dock's USB4 tunnels live caused two failures: an
  # intermittent dead-on-resume hang recoverable only by forced power-off (and
  # only ever while docked), and, on the resumes that survived, a dock that read
  # as authorized but re-enumerated nothing behind it — USB, ethernet and the
  # external displays all ride those tunnels — until a physical replug.
  #
  # So rather than repair a half-restored resume, take the USB4 controllers out
  # of the suspend path entirely: unbind every Thunderbolt host controller (NHI)
  # with a device attached before suspend, rebind after. Idle NHIs stay bound:
  # an unbound one sits in D0 and blocks S0i3. Replaces the old `tb-redock`,
  # whose "surgical" deauth/reauth almost never worked (0/9 and 0/5 in recent
  # boots) and which ended up doing this exact rebind on nearly every resume
  # anyway. See ADR 0008.
  #
  # No retry/verify on the rebind: a clean tear-down/bring-up is reliable and a
  # rare failure costs a replug, not a hang. The unbound NHIs are recorded in
  # /run so resume rebinds exactly them — on tmpfs, so a cold boot (where the
  # kernel binds them itself) finds nothing to do. Steps log with a `[tb-sleep]`
  # tag.
  #
  # The rebind alone still left external DP wrong after overnight sleeps — first
  # dark, later back but capability-pruned, both the same race: amdgpu probes a
  # DP connector the instant its tunnel appears and never probes it again. So
  # resume also runs a capability check and software-replugs any panel that came
  # back worse than it went to sleep.
  #
  # Both hooks run from systemd's near-empty sleep environment, hence an explicit
  # PATH rather than a store path per call.
  sleepPath = pkgs.lib.makeBinPath [pkgs.coreutils pkgs.systemd];

  tbSleepDown = pkgs.writeShellScript "tb-sleep-down" ''
    export PATH=${sleepPath}
    tag="[tb-sleep]"; drv=/sys/bus/pci/drivers/thunderbolt
    : > /run/tb-nhi-unbound
    for d in "$drv"/0000:*; do
      [ -e "$d" ] || continue
      n=''${d##*/}
      # Only tear down a domain that actually has a device behind its host
      # router (`N-0/N-<route>`). The PCI core holds every *unbound* device in
      # D0, so an unbound NHI vetoes S0i3 for the whole sleep — the "didn't
      # reach deepest state" drain. An idle NHI left bound lets the thunderbolt
      # driver suspend it, and there are no tunnels on it to hang on.
      if ! ls -d "$d"/domain*/*-0/*-[1-9]* >/dev/null 2>&1; then
        echo "$tag $n idle, left bound"
        continue
      fi
      echo "$n" >> /run/tb-nhi-unbound
      if echo "$n" > "$drv/unbind" 2>/dev/null; then
        echo "$tag unbound $n"
      else
        echo "$tag unbind $n failed"
      fi
    done

    # Snapshot what each lit external panel could do, so resume can tell "came
    # back" from "came back degraded". The glob excludes the internal panel
    # (card1-eDP-1 has no "-DP-"), so an undocked suspend records nothing and
    # resume skips the check entirely.
    #
    # Keyed by EDID hash, not connector name, because the connector follows the
    # *port*: the portable has been both DP-7 (dock) and DP-2 (direct USB4). The
    # value is the mode COUNT, since sysfs prints one line per mode including
    # per-refresh duplicates — so it catches a refresh-rate pruning and not just
    # a resolution one.
    #
    # High-water mark, never narrowed: suspending while already degraded must not
    # enshrine that as the baseline. /run being tmpfs means a cold boot starts
    # clean, which is right — it probes every panel with the fabric settled.
    mkdir -p /run/tb-dp
    : > /run/tb-dp/expected
    for s in /sys/class/drm/card*-DP-*/status; do
      d=''${s%/status}
      [ "$(cat "$s" 2>/dev/null)" = connected ] || continue
      [ -s "$d/edid" ] || continue
      key=$(sha256sum < "$d/edid" | cut -c1-16)
      cur=$(wc -l < "$d/modes")
      old=0
      [ -f "/run/tb-dp/$key" ] && old=$(cat "/run/tb-dp/$key")
      [ "$cur" -gt "$old" ] && echo "$cur" > "/run/tb-dp/$key"
      echo "$key ''${d##*/}" >> /run/tb-dp/expected
      echo "$tag ''${d##*/} lit at suspend: $cur modes (baseline $(cat "/run/tb-dp/$key"))"
    done
  '';

  tbSleepUp = pkgs.writeShellScript "tb-sleep-up" ''
    export PATH=${sleepPath}
    tag="[tb-sleep]"; drv=/sys/bus/pci/drivers/thunderbolt
    if [ -f /run/tb-nhi-unbound ]; then
      while read -r n; do
        if echo "$n" > "$drv/bind" 2>/dev/null; then
          echo "$tag rebound $n"
        else
          echo "$tag rebind $n failed (already bound?)"
        fi
      done < /run/tb-nhi-unbound
      rm -f /run/tb-nhi-unbound
    fi

    # Nothing external was lit at suspend — undocked resume, no display work to do.
    [ -s /run/tb-dp/expected ] || exit 0

    # Connector directory currently showing the panel with EDID key $1, if any.
    conn_for() {
      for s in /sys/class/drm/card*-DP-*/status; do
        d=''${s%/status}
        [ "$(cat "$s" 2>/dev/null)" = connected ] || continue
        [ -s "$d/edid" ] || continue
        [ "$(sha256sum < "$d/edid" | cut -c1-16)" = "$1" ] && { echo "$d"; return 0; }
      done
      return 1
    }

    # A physical unplug/replug, in software: `0` releases the sink and drops the
    # link, `1` runs a full HPD detect — fresh link-cap verification, fresh EDID,
    # rebuilt mode list, hotplug event to userspace. The glob is because the
    # debugfs dir is reachable by both PCI address and minor-number symlink.
    #
    # This is the ONLY way to re-probe a DP connector from userspace on amdgpu.
    # Writing `detect` to the connector's sysfs `status` — what this used to do —
    # cannot work: amdgpu just reports its cached sink and never touches the link.
    replug() {
      n=''${1##*/}; n=''${n#*-}
      for th in /sys/kernel/debug/dri/*/"$n"/trigger_hotplug; do
        [ -e "$th" ] || continue
        echo 0 > "$th" 2>/dev/null || return 1
        sleep 2
        echo 1 > "$th" 2>/dev/null || return 1
        sleep 3
        return 0
      done
      return 1
    }

    # Phase 1 — wait for EVERY panel that was lit at suspend, matched by its own
    # EDID. Deliberately not "any DP connector reads connected", which is what
    # this used to test: the OLED is on a direct USB4 port and back within a
    # second, so that tripped instantly and declared victory ~5s before the
    # dock's panel had even reappeared.
    for i in $(seq 1 20); do
      missing=0; back=0
      while read -r key name; do
        if conn_for "$key" >/dev/null; then back=$((back + 1)); else missing=1; fi
      done < /run/tb-dp/expected
      [ "$missing" = 0 ] && break
      # Not one panel back after 8s means an undocked resume — suspended at the
      # desk, woken elsewhere. Nothing is coming, so don't spend the budget
      # proving it. A merely slow dock always has the direct-USB4 OLED back well
      # before this, so it keeps the full 20s.
      [ "$i" -ge 8 ] && [ "$back" = 0 ] && break
      sleep 1
    done
    [ "$missing" = 0 ] && echo "$tag all external panels back after ''${i}s" \
      || echo "$tag some external panels still absent after ''${i}s; forcing detect"

    # A panel that never came back is the old black-screen failure: amdgpu probed
    # while the tunnel was down, got nothing, gave up. Force a detect on every
    # *disconnected* external connector — free when there's genuinely nothing
    # there, and no display to flicker.
    if [ "$missing" != 0 ]; then
      for s in /sys/class/drm/card*-DP-*/status; do
        d=''${s%/status}
        [ "$(cat "$s" 2>/dev/null)" = connected ] && continue
        n=''${d##*/}; n=''${n#*-}
        for th in /sys/kernel/debug/dri/*/"$n"/trigger_hotplug; do
          [ -e "$th" ] && echo 1 > "$th" 2>/dev/null
        done
      done
      sleep 3
    fi

    # Phase 2 — a panel can also come back CONNECTED BUT DEGRADED. amdgpu probes
    # the moment the tunnel appears, so if the dock's retimers are still settling
    # the link trains low, mode validation prunes what it can't carry, and
    # nothing re-probes. The portable comes back with 4 modes instead of 8,
    # kanshi's pinned 2560x1440@144 then can't apply, and since kanshi commits a
    # profile atomically the ENTIRE profile aborts — which is why the felt symptom
    # is "the portable resumes at a junk resolution and only a replug fixes it".
    # So replug it in software until its mode list is back. Only degraded panels
    # are touched, so a healthy resume stays silent and adds no flicker.
    while read -r key name; do
      want=$(cat "/run/tb-dp/$key" 2>/dev/null || echo 0)
      for try in 1 2 3; do
        d=$(conn_for "$key") || { echo "$tag $name never came back"; break; }
        have=$(wc -l < "$d/modes")
        if [ "$have" -ge "$want" ]; then
          [ "$try" = 1 ] || echo "$tag ''${d##*/} restored to $have modes"
          break
        fi
        echo "$tag ''${d##*/} came back degraded ($have of $want modes) — replug $try/3"
        replug "$d" || { echo "$tag no trigger_hotplug for ''${d##*/}; left degraded"; break; }
      done
    done < /run/tb-dp/expected

    udevadm trigger --subsystem-match=drm --action=change 2>/dev/null || true
  '';
in {
  imports = [
    ./framework-tlp-advanced.nix
  ];

  # ON TRIAL since 2026-12-11: panel self-refresh. nixos-hardware turns it off
  # for every Framework 13 AMD (`amdgpu.dcdebugmask=0x10`, drm/amd#3647: the
  # screen goes slow to update, or the desktop hangs), and with it goes the
  # largest idle saving still on the table — a static screen otherwise keeps
  # the whole display pipeline scanning out. Nobody has confirmed that bug
  # fixed on this panel, so if the screen starts stuttering, lagging behind
  # input or freezing, this is the first suspect: delete the line, or step
  # down with `disablePsrSu = true` (plain PSR, no selective update) or
  # `disableReplay = true`. A kernel parameter, so it takes a reboot; to get
  # one boot with PSR off again, add `amdgpu.dcdebugmask=0x10` to the entry at
  # the systemd-boot menu.
  hardware.amdgpu.dcDebugMask.disablePsr = false;

  # Install Framework-specific tools for hardware monitoring
  environment.systemPackages = with pkgs; [
    fw-ectool
    framework-tool
  ];

  systemd.services = {
    disable-fingerprint-led = {
      description = "Disable Framework Laptop Fingerprint LED at boot";
      wantedBy = ["multi-user.target"];
      after = ["multi-user.target"];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;

        ExecStart = "${pkgs.fw-ectool}/bin/ectool led power off";
      };
    };

    set-default-brightness = {
      description = "Set default brightness level";
      wantedBy = ["multi-user.target"];
      after = ["multi-user.target"];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;

        ExecStart = "${pkgs.brightnessctl}/bin/brightnessctl set 42%";
      };
    };

    # Replaces powerManagement.powerDownCommands/powerUpCommands (removed in
    # NixOS 26.11) with the semantics the nixos `sleep-actions` service used:
    # `before` sleep.target so ExecStart runs on the way in, StopWhenUnneeded so
    # the unit stops on resume and fires ExecStop, and oneshot + RemainAfterExit
    # to keep it active across the sleep so that stop only happens on the way out.
    tb-sleep = {
      description = "Thunderbolt teardown around s2idle + external-DP repair on resume";
      wantedBy = ["sleep.target"];
      before = ["sleep.target"];
      unitConfig.StopWhenUnneeded = true;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = tbSleepDown;
        ExecStop = tbSleepUp;
        # ExecStop's worst case is ~35s (20s waiting for a panel that never returns,
        # then 3 replug cycles at 5s). Well under the 90s default, but pinned so a
        # future retry budget can't silently start getting SIGKILLed mid-replug.
        TimeoutStopSec = "120s";
      };
    };
  };

  # Services
  services = {
    fwupd = {
      enable = true;
      extraRemotes = ["lvfs-testing"];
    };

    # No hibernation here: ZFS root forces `nohibernate` and the firmware
    # exposes no S3, so `suspend-then-hibernate` would degrade to a permanent
    # s2idle that never powers off. Plain `suspend` is the only real state.
    logind.settings.Login = {
      HandleLidSwitch = "suspend";
      HandleLidSwitchDocked = "ignore";
      HandleLidSwitchExternalPower = "ignore";
      HandlePowerKey = "suspend";
    };

    # No thermald: it is Intel-only and exited at every boot here with
    # "Unsupported cpu model or platform". The EC and the platform profile do
    # the thermal work on this machine.

    # Enable TRIM for SSD health
    fstrim.enable = true;
  };

  # Breadcrumb: if a dead-on-resume hang ever survives the teardown above, the
  # persistent journal names the last device that made it down. Only emits
  # during suspend/resume. See ADR 0008.
  systemd.tmpfiles.rules = ["w /sys/power/pm_debug_messages - - - - 1"];

  # Pin the MT7925 Wi-Fi to power/control=on: once runtime-suspended it wedges in
  # "driver own failed" (-EIO) and only a cold power cycle recovers it. The TLP
  # denylists don't get us to `on` — they only make TLP *skip* the device, while
  # the mt7925e driver itself sets power/control=auto when it binds. So this MUST
  # fire on `bind`, after probe: an `add`-only rule is silently reverted the
  # moment the driver attaches. Matching by ID survives bus renumbering, and a
  # child pinned `on` keeps its parent root port active too.
  services.udev.extraRules = ''
    ACTION=="add|bind", SUBSYSTEM=="pci", ATTR{vendor}=="0x14c3", ATTR{device}=="0x0717", ATTR{power/control}="on"

    # Stop peripherals waking the box out of s2idle with the lid shut. Any wake
    # source that fires on a timer turns a closed-lid suspend into a
    # wake/re-suspend loop, since logind sees the lid still closed and
    # immediately re-suspends: one overnight run logged 742 cycles (~1 every
    # 41s) and flattened the battery. Neither device below can be used from a
    # closed lid and both had wakeup enabled, so denying it is pure upside.
    # Matched by stable ID so bus renumbering doesn't lose them.
    #   046d:c547 = Logitech USB Receiver (wireless mouse/kbd dongle)
    #   PIXA3854  = internal I2C-HID touchpad
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="046d", ATTR{idProduct}=="c547", ATTR{power/wakeup}="disabled"
    ACTION=="add", SUBSYSTEM=="i2c", KERNEL=="i2c-PIXA3854:00", ATTR{power/wakeup}="disabled"

    # The ACPI battery is a wake source too, and the same loop. At or below its
    # alarm level (10%) the kernel turns every EC battery report — one a minute
    # while discharging — into a full resume, so userspace can hibernate.
    # Nothing here can (no S4), so logind just re-suspends 30s later. On
    # 2026-11-21 the box slept 79h straight at ~0.5 W, crossed 10%, then burned
    # its last hour on 65 wake/suspend cycles and died; asleep, that 10% is
    # another ~11h of standby. Awake, upower still powers off at 2%.
    # `bind` because `battery` is a module and only its probe makes the device
    # wakeup-capable; `platform` for kernels where it is a platform driver.
    ACTION=="add|bind", SUBSYSTEM=="acpi|platform", KERNEL=="PNP0C0A:00", ATTR{power/wakeup}="disabled"
  '';

  # TLP is configured in ./framework-tlp-advanced.nix; keep PPD off to avoid overlap
  services.power-profiles-daemon.enable = false;
  services.tlp.enable = true;

  # Leave CPU scaling to TLP to avoid duelling tuners
  services.auto-cpufreq.enable = false;
}
