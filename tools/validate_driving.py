"""Run from an imported Godot 4.8 checkout. Uses the release test routes and no player scores."""
import argparse
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".godot"


def run(engine, name, banner, rendered=False):
    args = [engine, "--path", str(ROOT), "--audio-driver", "Dummy"]
    if rendered:
        args += ["--resolution", "1280x720", "--disable-vsync", "--max-fps", "120", "--position", "-1600,0"]
    else:
        args += ["--headless", "--fixed-fps", "120"]
    args += ["--script", f"res://tests/{name}.gd"]
    if name == "measure_maneuvers":
        args += ["--", "--adaptive"]
    print(f"Running {name}", flush=True)
    output = subprocess.run(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            timeout=600, encoding="utf-8", errors="replace")
    (OUT / f"{name}.log").write_text(output.stdout, encoding="utf-8")
    if output.returncode or banner not in output.stdout or "ERROR:" in output.stdout:
        raise RuntimeError(f"Check .godot/{name}.log")
    return output.stdout


def comparison(measurements, sweep):
    # MotorTrend, One-Year Test Verdict: 2003 Mitsubishi Lancer Evolution.
    # These are gaps to published runs, not errors attributable to the physics alone.
    sprint, braking = map(float, re.search(r"([\d.]+) s from brake release, .*? ([\d.]+) m with brakes", measurements).groups())
    quarter, trap = map(float, re.search(r"TC=false\] quarter mile ([\d.]+) s at ([\d.]+) mph", measurements).groups())
    lateral = [float(v) for v in re.findall(r"lateral ([\d.]+) g", measurements)]
    if len(lateral) != 4:
        raise ValueError("Expected four circle measurements")
    rows = [
        ("0-60 mph TC on (s)", sprint, 4.6),
        ("60-0 mph TC on (m)", braking, 32.31),
        ("Best 3 s lateral TC on (g)", max(lateral), 0.96),
        ("Quarter mile TC off (s)", quarter, 13.1),
        ("Quarter mile TC off (mph)", trap, 105.1),
        ("Slalom TC off (km/h, protocols differ)", sweep["slalom"]["best_both_kmh"], 71.4 * 1.609344),
    ]
    return {label: {"simulation": sim, "reference": ref, "gap_pct": round(100*(sim/ref-1), 2)}
            for label, sim, ref in rows}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("godot", help="Godot console executable")
    parser.add_argument("--headless", action="store_true", help="Verify the drive without timing graphics")
    args = parser.parse_args()
    evo = run(args.godot, "measure_evo", "EVO MEASUREMENTS COMPLETE")
    run(args.godot, "measure_maneuvers", "[Adaptive] lane_change")
    sweep = json.loads((OUT / "adaptive.json").read_text())
    report = {"release": json.loads((ROOT / "version.json").read_text()),
              "evo": comparison(evo, sweep), "sweep": sweep}
    for name, banner in [("measure_turn_one", "TURN ONE MEASUREMENTS COMPLETE"),
                         ("verify_bumps", "BUMP CHECKS PASSED"),
                         ("verify_suspension", "SUSPENSION CHECKS PASSED"),
                         ("verify_powertrain", "POWERTRAIN CHECKS PASSED"),
                         ("verify_braking", "BRAKING CHECKS PASSED"),
                         ("verify_audio", "AUDIO CHECKS PASSED"),
                         ("verify_updater", "UPDATER CHECKS PASSED"),
                         ("verify_recovery", "HIGH SPEED RECOVERY CHECKS PASSED")]:
        log = run(args.godot, name, banner)
        report[name] = [s for s in log.splitlines() if re.match(r"^(?:\[?(?:AWD|FWD|RWD)\b|flat |bumps )", s)]
        if not report[name]:
            raise ValueError(f"No measurements for {name}")
    log = run(args.godot, "run_benchmark", "BENCHMARK CHECKS PASSED", not args.headless)
    if not args.headless:
        report["performance"] = [json.loads(s.split("] ", 1)[1]) for s in log.splitlines() if s.startswith("[Benchmark] ")]
        if len(report["performance"]) != 2:
            raise ValueError("Missing performance route")
    path = OUT / f"driving-{report['release']['build']}{'-headless' if args.headless else ''}.json"
    path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report["evo"], indent=2), path)


if __name__ == "__main__":
    main()
