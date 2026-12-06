#!/usr/bin/env python3
"""Drive orchid's case fans from the DIMM temperature.

The BIOS fan curves follow the CPU, and a memory-bound load (Strata streaming experts, a
memory test) leaves the CPU tepid while the DDR5 modules cook: 2026-10-09, DIMMs at 72 C
with the fans at 700-1000 rpm, stressapptest failing from minute 33, the same kit clean for
four hours at 55 C with the fans at 2000 rpm. The Nuvoton NCT6799 behind the fan headers
cannot see the DIMMs; Linux can, through the spd5118 sensors on the modules.

Every few seconds: read the hottest DIMM and the CPU Tctl, map each to a duty through its
own line, and write two duties to the PWM headers in manual mode. The radiator group (the
LF III 360's fans and its VRM fan) takes the higher of the DIMM and CPU duties: its fans
exhaust over the DIMMs and cool them more than the case fans do. The case fans take the
DIMM duty alone. The AIO pump (CPU_FAN2/WP, hwmon pwm1) follows the CPU alone, from
20 % (~1240 rpm) at 60 C to 100 % (~2800) at 80: at 100 % it was the loudest thing in
the case at idle (2026-12-05), and pump speed only matters once the CPU makes heat.
It follows the mean Tctl of the last 30 s and falls at most 0.5 % a second: on the
instant Tctl, a 3 s spike (opening an app, 54 -> 70 C) took it from 1270 to 2500 rpm
for a minute (~/fantest/spike.csv). The radiator group still follows the instant Tctl.

The night survey of 2026-12-04 (~/fantest/fancurve.csv) set the numbers. At full
all-core load, Tctl was 75.7 C with the radiator at 20 % (980 rpm) and 74.2 C at 75 %
(2360 rpm): the 7800X3D is limited by its die, not the radiator, so the CPU line starts
at 80. Under a CPU + GPU load the GPU junction read 86 C with the case fans at 20 % and
85 C at 75 %. Under stressapptest the DIMMs settled at 58 C with the radiator at 30 %
and the case fans at 60 %, and at 54 C with those swapped. The floor is 10 % (radiator ~720 rpm, VRM fan ~600,
case fans ~490): at idle that kept the DIMMs below 50, where both lines start
climbing. On exit put the
headers back to the BIOS's automatic mode (pwm_enable=5), so a stopped service never leaves
the fans parked. The hwmon paths are found by chip name, not hwmon number, since those move.
"""

import argparse
from collections import deque
import glob
import signal
import sys
import time


def hwmon_by_name(name):
    for h in glob.glob("/sys/class/hwmon/hwmon*"):
        try:
            if open(h + "/name").read().strip() == name:
                yield h
        except OSError:
            pass


def read_milli(path):
    try:
        return int(open(path).read()) / 1000
    except (OSError, ValueError):
        return None


def duty(temp, low, high, floor):
    """Linear from `floor` at `low` C to 100 % at `high` C."""
    if temp is None:
        return floor
    if temp <= low:
        return floor
    if temp >= high:
        return 100
    return floor + (100 - floor) * (temp - low) / (high - low)


def main():
    ap = argparse.ArgumentParser(description="Drive the case fans from the DIMM temperature")
    ap.add_argument("--chip", default="nct6799", help="hwmon name of the fan controller")
    ap.add_argument("--floor", type=int, default=10, help="minimum duty, percent")
    ap.add_argument("--dimm-low", type=float, default=50)
    ap.add_argument("--dimm-high", type=float, default=62)
    ap.add_argument("--cpu-low", type=float, default=80)
    ap.add_argument("--cpu-high", type=float, default=92)
    ap.add_argument("--pump", default="pwm1", help="the AIO pump header, which follows the CPU alone")
    ap.add_argument("--pump-floor", type=int, default=20, help="minimum pump duty, percent")
    ap.add_argument("--pump-low", type=float, default=60)
    ap.add_argument("--pump-high", type=float, default=80)
    ap.add_argument("--pump-avg", type=float, default=30, help="seconds of Tctl the pump averages")
    ap.add_argument("--pump-fall", type=float, default=0.5, help="max pump drop, percent per second")
    ap.add_argument("--radiator", default="pwm2,pwm4", help="headers that also follow the CPU")
    ap.add_argument("--interval", type=float, default=5)
    ap.add_argument("--once", action="store_true", help="print the decision and exit")
    a = ap.parse_args()

    chips = list(hwmon_by_name(a.chip))
    if not chips:
        print(f"no hwmon named {a.chip}; is nct6775 loaded?", file=sys.stderr)
        return 1
    pwms = sorted(p for c in chips for p in glob.glob(c + "/pwm[0-9]"))
    k10 = list(hwmon_by_name("k10temp"))

    def restore(*_):
        for p in pwms:
            try:
                open(p + "_enable", "w").write("5")
            except OSError:
                pass
        print("fans back to BIOS auto", file=sys.stderr, flush=True)
        sys.exit(0)

    if not a.once:
        signal.signal(signal.SIGTERM, restore)
        signal.signal(signal.SIGINT, restore)
        for p in pwms:
            open(p + "_enable", "w").write("1")

    last = None
    pump = 0
    cpu_hist = deque(maxlen=max(1, round(a.pump_avg / a.interval)))
    while True:
        dimm = max((read_milli(h + "/temp1_input") for h in hwmon_by_name("spd5118")),
                   default=None, key=lambda t: t or -1)
        cpu = max((read_milli(h + "/temp1_input") for h in k10), default=None, key=lambda t: t or -1)
        case = duty(dimm, a.dimm_low, a.dimm_high, a.floor)
        rad = max(case, duty(cpu, a.cpu_low, a.cpu_high, a.floor))
        if cpu is not None:
            cpu_hist.append(cpu)
        cpu_avg = sum(cpu_hist) / len(cpu_hist) if cpu_hist else None
        pump = max(duty(cpu_avg, a.pump_low, a.pump_high, a.pump_floor), pump - a.pump_fall * a.interval)
        val = {p: round(255 * pump / 100) if p.endswith("/" + a.pump) else round(255 * (rad if p.rsplit("/", 1)[1] in a.radiator.split(",") else case) / 100)
               for p in pwms}
        if a.once:
            print(f"dimm {dimm} C, cpu {cpu} C -> radiator {rad:.0f} %, case {case:.0f} %, {a.pump} {pump:.0f} %:",
                  " ".join(f"{p.rsplit('/', 1)[1]}={v}" for p, v in val.items()))
            return 0
        # A resume from suspend hands the headers back to the BIOS curve (pwm_enable=5),
        # after which every pwm write fails with EBUSY; take them back.
        for p in pwms:
            if open(p + "_enable").read().strip() != "1":
                open(p + "_enable", "w").write("1")
                last = None
        if val != last:
            for p in pwms:
                try:
                    open(p, "w").write(str(val[p]))
                except OSError as e:
                    print(f"{p}: {e}", file=sys.stderr, flush=True)
            last = val
        time.sleep(a.interval)


if __name__ == "__main__":
    sys.exit(main())
