#!/usr/bin/env python3
"""Colour every LED in orchid (the DIMMs, the 9070 XT's fans and side strip, the board's
underglow and its RGB headers) by how hot the whole box is: Miku teal (#39C5BB, her hair) at idle,
green, yellow and orange on the way up, fire red with everything at its worst.

The heat is the mean of three parts, each scaled from its idle reading to the worst
seen in the 2026-12 case: CPU Tctl 45-85 C, GPU junction 35-95 C, hottest DIMM
38-58 C. A passthrough VM takes the 9070 XT, and its sensor, away from Linux; then the
mean is of the other two. It is smoothed over ~15 s so the X3D's short Tctl spikes
(opening an app) don't flash the sticks.

OpenRGB's CLI detects devices on every call, so it runs with every detector off but these
three devices' (~1 s a call). That caps it at about one update a second, so it fades
instead: each second it moves at most 1/100 of the scale toward the target, so idle to
full load is a ~1 min sweep through every shade. A real 30 fps fade would need OpenRGB's
server, which would hold the 9070 XT's i2c bus open while a VM takes the card. The
9070 XT is found through amdgpu's i2c bus, so while a VM has the card it is simply not there.

Since 2026-12-06 they show the trans flag instead (FLAG below; False brings the heat
scale back): one flag down each DIMM, the GPU's fans blue-white-blue over a pink side
strip, the board's zones striped. It is only redrawn when it changes: going dark, coming
back, or the 9070 XT leaving for a VM or returning.

All of them go dark while a /run/user/*/case-leds-off file exists: swayidle creates it when
the screens and the desk strip go off for idle, and removes it when they come back
(homes/orchid/lights.nix).
"""

import glob
import json
import os
import subprocess
import sys
import time

DETECTORS = ("Corsair DRAM", "Corsair Vengeance RGB DRAM", "Gigabyte Radeon RX 9070 XT GAMING OC", "ASRock Polychrome USB")
STOPS = [(0.0, (57, 197, 187)),  # Miku teal, #39C5BB
         (0.33, (0, 255, 80)),   # green
         (0.6, (255, 200, 0)),   # yellow
         (0.8, (255, 90, 0)),    # orange
         (1.0, (255, 15, 0))]    # fire red
FLAG = True
B, P, W = "5BCEFA", "FF5A8C", "FFFFFF"  # the flag's own pink, F5A9B8, is near white on an RGB LED


def read_milli(path):
    try:
        return int(open(path).read()) / 1000
    except (OSError, ValueError):
        return None


def hwmons(name, device=""):
    for h in glob.glob("/sys/class/hwmon/hwmon*"):
        try:
            if open(h + "/name").read().strip() == name and device in os.path.realpath(h + "/device"):
                yield h
        except OSError:
            pass


def heat():
    """Mean of each part's 0-1 position between idle and worst; None parts left out."""
    dimms = [read_milli(h + "/temp1_input") for h in hwmons("spd5118")]
    parts = [(next((read_milli(h + "/temp1_input") for h in hwmons("k10temp")), None), 45, 85),
             (next((read_milli(h + "/temp2_input") for h in hwmons("amdgpu", "0000:03:00.0")), None), 35, 95),
             (max((t for t in dimms if t is not None), default=None), 38, 58)]
    scaled = [min(max((t - lo) / (hi - lo), 0), 1) for t, lo, hi in parts if t is not None]
    return sum(scaled) / len(scaled) if scaled else 0, parts


def colour(h):
    for (t0, c0), (t1, c1) in zip(STOPS, STOPS[1:]):
        if h <= t1:
            f = (h - t0) / (t1 - t0)
            return "".join(f"{round(a + (b - a) * f):02X}" for a, b in zip(c0, c1))
    return "".join(f"{v:02X}" for v in STOPS[-1][1])


def stripes(n):
    """One flag over n LEDs up to 10; past that, 2-LED stripes over and over, since the
    ARGB headers report 80 LEDs whatever is plugged into them."""
    return ",".join([B, P, W, P, B][(2 * i + 1) * 5 // (2 * n) if n <= 10 else i // 2 % 5] for i in range(n))


def flag_args():
    args = ["-d", "corsair", "-m", "direct", "-c", stripes(10)]  # both DIMMs
    # Naming a device OpenRGB doesn't find fails the whole call, so the GPU only while amdgpu has it.
    if any(hwmons("amdgpu", "0000:03:00.0")):
        args += ["-d", "gigabyte", "-m", "direct", "-c", ",".join([B, B, W, P])]  # right, left, centre fan, side
    for zone, n in enumerate((1, 80, 80, 4, 80)):  # RGB header, ARGB 1, ARGB 2, PCB, ARGB 3/audio
        args += ["-d", "asrock", "-z", str(zone), "-m", "direct", "-c", stripes(n)]
    return args


def main():
    assert (colour(0), colour(0.6), colour(1)) == ("39C5BB", "FFC800", "FF0F00")
    assert stripes(10) == ",".join([B, B, P, P, W, W, P, P, B, B]) and stripes(3) == ",".join([B, W, B])
    assert stripes(80).startswith(",".join([B, B, P, P, W, W, P, P, B, B, B, B]))
    if "--once" in sys.argv:
        h, parts = heat()
        print(f"cpu/gpu/dimm {[p[0] for p in parts]} -> heat {h:.2f} -> {colour(h)}")
        return 0

    openrgb, conf = sys.argv[1], os.environ["RUNTIME_DIRECTORY"]

    def run(*args):
        # OpenRGB 1.1 sometimes segfaults on a call that works the next time (2026-12-05).
        r = subprocess.run([openrgb, "--noautoconnect", "--config", conf, *args], capture_output=True)
        if r.returncode:
            print(f"openrgb {' '.join(args)}: exit {r.returncode}", file=sys.stderr, flush=True)
        return r.returncode == 0

    path = conf + "/OpenRGB.json"
    for _ in range(5):  # writes OpenRGB.json, with every detector it knows set on
        if run("--list-devices") and os.path.exists(path):
            break
    cfg = json.load(open(path))
    cfg["Detectors"]["detectors"] = {k: k in DETECTORS for k in cfg["Detectors"]["detectors"]}
    json.dump(cfg, open(path, "w"))

    smooth, shown, last = None, None, None
    while True:
        t0 = time.monotonic()
        h = heat()[0]
        smooth = h if smooth is None else smooth + (h - smooth) / 15  # ~15 s mean at 1 s a step
        shown = smooth if shown is None else shown + max(-0.01, min(0.01, smooth - shown))
        if glob.glob("/run/user/*/case-leds-off"):
            args = ["--mode", "direct", "--color", "000000"]
        elif FLAG:
            args = flag_args()
        else:
            args = ["--mode", "direct", "--color", colour(round(shown * 100) / 100)]
        if args != last and run(*args):
            last = args
        time.sleep(max(0, 1 - (time.monotonic() - t0)))


if __name__ == "__main__":
    sys.exit(main())
