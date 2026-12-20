#!/usr/bin/env python3
"""Recompute the full-device numbers of every version from the measured ones.

Reads data/fpga/versions.csv and data/fpga/power_summary.csv, recomputes
copies, throughput, power and efficiency with the formulas below, and checks
each value against the number in the report (also stored in the CSV).

  ops per image = 512 x 512 x 17            (9 multiplications + 8 additions per pixel)
  copies        = min over used resources of floor(device capacity / use per module)
                  device: 487,200 ALMs, 4,510 DSP blocks, 7,110 M20Ks
  GOPS / module = ops per image / (cycles of test 7a / Restricted Fmax)
  P at Fmax     = P50 x Fmax / 50 MHz        (P50: Power Analyzer, one module at 50 MHz)
  device power  = 4.296 W (rest of the chip, counted once) + copies x P at Fmax

Usage:  python3 analysis/projection.py
"""
import csv
import os

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "data", "fpga")
CAP = {"ALMs_per_module": 487_200, "DSPs_per_module": 4_510, "M20Ks_per_module": 7_110}
OPS = 512 * 512 * 17
P_REST = 4.296


def main():
    ver = {r["version"]: r for r in csv.DictReader(open(os.path.join(DATA, "versions.csv")))}
    pwr = {r["version"]: r for r in csv.DictReader(open(os.path.join(DATA, "power_summary.csv")))}
    print(f"{'ver':<4}{'ALM':>5}{'DSP':>4}{'M20K':>5}{'Fmax':>8}{'copies':>7} {'limit':<5}"
          f"{'TOPS':>7}{'W':>7}{'GOPS/W':>8}   check")
    for v, r in ver.items():
        use = {k: int(r[k]) for k in CAP}
        cand = {k: CAP[k] // u for k, u in use.items() if u > 0}
        limit = min(cand, key=cand.get)
        copies = cand[limit]
        fmax = float(r["restricted_Fmax_MHz"])
        gops = OPS / (int(r["cycles_test7a"]) / fmax) / 1e3
        tops = copies * gops / 1e3
        p = pwr[v]
        p_fmax = float(p["P50_module_mW"]) * fmax / 50
        watts = P_REST + copies * p_fmax / 1e3
        eff = copies * gops / watts
        ok = (copies == int(r["copies"]) and abs(tops - float(r["device_TOPS_projected"])) < 0.01
              and abs(watts - float(p["device_power_W_projected"])) < 0.05
              and abs(eff - float(p["GOPS_per_W"])) < 0.5)
        tag = " (submitted)" if v == "K" else (" (discussion only)" if v in "LM" else "")
        print(f"{v:<4}{use['ALMs_per_module']:>5}{use['DSPs_per_module']:>4}{use['M20Ks_per_module']:>5}"
              f"{fmax:>8.2f}{copies:>7} { {'ALMs_per_module': 'ALM', 'DSPs_per_module': 'DSP', 'M20Ks_per_module': 'M20K'}[limit]:<5}{tops:>7.1f}{watts:>7.1f}{eff:>8.0f}"
              f"   {'ok' if ok else 'DIFFERS'}{tag}")


if __name__ == "__main__":
    main()
