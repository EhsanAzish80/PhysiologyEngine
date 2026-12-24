"""Add read-only diagnostics to the reproduced public rolling control; no candidate.

Requires the accepted output of reproduce_public_control.py. Per-recording
artifacts stay in external scratch; only reviewed public aggregates belong in Git.
"""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess

from reproduce_public_control import RELEASE, load, require, run, sha


def inside(at, spans):
    return any(start <= at < end for start, end in spans)


def quantiles(values):
    return {"min": min(values), "q1": statistics.quantiles(values, n=4)[0],
            "median": statistics.median(values), "q3": statistics.quantiles(values, n=4)[2],
            "max": max(values)} if len(values) >= 2 else None


def summarize(root):
    counts, runs = Counter(), []
    z_mild, strain_mild, night_offsets, scales = [], [], [], []
    for path in sorted((root / "inputs").glob("*.json")):
        inp = json.loads(path.read_text())
        if inp["scenario"] != "bidsleep-multinight":
            continue
        ticks = json.loads((root / "results" / (path.stem + "--v2.json")).read_text())
        counts["runs"] += 1
        baseline = next(b for b in inp["baselines"] if b["segment"] == "Night")
        scale = max(6, baseline["hrSpread"])
        scales.append(scale)
        counts["floor_binding_runs"] += baseline["hrSpread"] < 6
        sleep_hr = [s["hr"] for s in inp["samples"] if s.get("hr") is not None and inside(s["timestamp"], inp["asleep"])]
        offset = statistics.median(sleep_hr) - baseline["hr"]
        night_offsets.append(offset)
        mild = asleep = 0
        first_mild = False
        # Only distinguish observed entry strain, not a counterfactual cause.
        prior_episode = None
        episode_entry = None
        episodes = []
        for a, b in inp["asleep"]:
            if episodes and a - episodes[-1][1] <= 1200:
                episodes[-1][1] = max(episodes[-1][1], b)
            else:
                episodes.append([a, b])
        for tick in ticks:
            at = tick["time"]
            d = tick.get("diagnostic")
            episode = next((a for a, b in episodes if a <= at < b), None)
            if d and episode != prior_episode:
                episode_entry = d["strainBefore"] if episode is not None else None
                prior_episode = episode
            if not inside(at, inp["asleep"]):
                continue
            asleep += 1
            counts["asleep_ticks"] += 1
            counts["state_" + tick["state"]] += 1
            if not tick["assessed"]:
                continue
            require(d is not None, "Assessed tick lacks diagnostic")
            counts["assessed_asleep_ticks"] += 1
            hr = 0.20 * d["hrScore"]
            duration = 0.10 * d["elevatedScore"]
            current = hr + duration  # This cohort has no HRV observations.
            accumulating = current > 0.13
            duration_decisive = accumulating and hr <= 0.13
            counts["accumulating_asleep_ticks"] += accumulating
            counts["duration_decisive_asleep_ticks"] += duration_decisive
            counts["standalone_hr_accumulating_asleep_ticks"] += hr > 0.13
            counts["decaying_asleep_ticks"] += d["decay"]
            counts["fresh_hrv_asleep_ticks"] += tick["freshHRV"]
            counts["moving_asleep_ticks"] += d["activity"] == "moving"
            if tick["state"] != "Yellow":
                continue
            mild += 1
            z_mild.append(tick["zHR"])
            strain_mild.append(tick["strain"])
            counts["mild_current_accumulating_ticks"] += accumulating
            counts["mild_duration_decisive_ticks"] += duration_decisive
            counts["mild_current_not_accumulating_ticks"] += not accumulating
            counts["mild_decaying_ticks"] += d["decay"]
            counts["mild_z_le_zero_ticks"] += tick["zHR"] <= 0
            counts["mild_z_le_one_ticks"] += tick["zHR"] <= 1
            counts["mild_preliminary_calm_ticks"] += tick["preliminary"] == "Green"
            counts["mild_strain_ge90_ticks"] += tick["strain"] >= 90
            counts["mild_observed_entry_strain_ge20_ticks"] += episode_entry is not None and episode_entry >= 20
            if not first_mild:
                counts["runs_with_mild"] += 1
                counts["first_mild_duration_decisive_runs"] += duration_decisive
                first_mild = True
        runs.append({"asleep": asleep, "mild": mild, "nightOffsetBPM": offset})
    require(counts["runs"] == 206 and counts["asleep_ticks"] == 156037, "Rolling denominator drift")
    require(counts["state_Yellow"] == 36197, "Mild count drift")
    # Aggregate run distributions only. Do not publish subject/run identifiers.
    return {"counts": dict(counts), "mildZHR": quantiles(z_mild),
            "mildStrain": quantiles(strain_mild), "nightMedianOffsetBPM": quantiles(night_offsets),
            "usedNightScaleBPM": quantiles(scales),
            "perRunMildShare": quantiles([r["mild"] / r["asleep"] for r in runs if r["asleep"]])}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--control-run", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    args = p.parse_args()
    control, out = args.control_run.resolve(), args.output.resolve()
    scratch = Path("/Volumes/Lacie/AI-Scratch/codex")
    require(Path("/Volumes/Lacie").is_mount() and os.access(scratch, os.W_OK), "LaCie unavailable")
    require(out.is_relative_to(scratch) and not out.exists(), "Use a fresh external scratch directory")
    registration = json.loads((control / "registration.json").read_text())
    require(sha(control / "registration.json") == (control / "registration.sha256").read_text().strip(), "Registration drift")
    require(json.loads((control / "manifest.json").read_text())["status"] == "PASS", "Control must pass first")
    require(registration["releaseCommit"] == RELEASE, "Wrong production control")
    source = control / "package/Tests/ControlReplay"
    for name, expected in registration["sourceHashes"].items():
        require(sha(source / Path(name).name) == expected, "Control source drift")
    require(sha(source / "ReplayTests.swift") == registration["generatedReplayHash"], "Replay source drift")
    out.mkdir()
    manifest = {"status": "INCOMPLETE", "releaseCommit": RELEASE, "candidate": None,
                "controlRegistration": sha(control / "registration.json"), "inputs": {},
                "sourceHashes": registration["sourceHashes"], "runnerHash": sha(Path(__file__))}
    def save():
        (out / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    save()
    try:
        shutil.copytree(control / "package", out / "package")
        target = out / "package/Tests/ControlReplay/ReplayTests.swift"
        text = target.read_text()
        old = " struct Tick:Codable {"
        new = ''' struct Diagnostic:Codable {
  let strainBefore,deltaMinutes,loadTotal,hrScore,elevatedScore:Double
  let decay:Bool
  let activity:String
 }
 struct Tick:Codable {
  var diagnostic:Diagnostic? = nil'''
        require(text.count(old) == 1, "Unexpected Tick declaration")
        text = text.replace(old, new)
        old = "ticks.append(.init(contextAllowance:trace?.contextAllowance,"
        new = '''ticks.append(.init(diagnostic:trace.map { s in Diagnostic(strainBefore:s.strainBefore,
    deltaMinutes:s.deltaMinutes,loadTotal:s.loadScoreUsed,hrScore:s.hrDeviation,
    elevatedScore:engine.currentContext?.elevatedHRScore ?? 0,decay:s.decayApplied,
    activity:s.activityContext) },contextAllowance:trace?.contextAllowance,'''
        require(text.count(old) == 1, "Unexpected Tick capture")
        target.write_text(text.replace(old, new))
        manifest["diagnosticHarnessHash"] = sha(target)
        root = out / "replay"
        (root / "inputs").mkdir(parents=True)
        (root / "results").mkdir()
        originals = []
        for path in sorted((control / "replay/bidsleep/v2/inputs").glob("*bidsleep-multinight.json")):
            require(sha(path) == registration["inputs"]["bidsleep/" + path.name], "Input drift")
            manifest["inputs"][path.name] = sha(path)
            shutil.copyfile(path, root / "inputs" / path.name)
            originals.append(path)
        require(len(originals) == 206, "Wrong rolling run count")
        # Fictitious, HR-only steady oscillation: production mechanism check,
        # not a candidate run or an observed participant trajectory.
        start, end = 1735689600, 1735689600 + 5400
        fixture = dict(subject="synthetic", timezone="UTC", scenario="synthetic-duration",
                       start=start, end=end, asleep=[[start-3600, end]], sleep=[], events=[],
                       samples=[dict(timestamp=t, hr=77 if (t-start)//30 % 2 == 0 else 81,
                                     hrv=None, moving=0) for t in range(start-3600, end, 30)],
                       baselines=[dict(segment=s, hr=70, hrSpread=6, hrv=50, hrvSpread=20)
                                  for s in ["Night", "Morning", "Midday", "Evening"]])
        synthetic = root / "inputs/synthetic--synthetic-duration.json"
        synthetic.write_text(json.dumps(fixture))
        manifest["syntheticHash"] = sha(synthetic)
        command = ["swift", "test", "--build-system", "native", "--package-path", str(out / "package"),
                   "--scratch-path", str(out / "build"), "--cache-path", str(out / "cache"),
                   "--config-path", str(out / "config"), "--security-path", str(out / "security"),
                   "--disable-sandbox", "-c", "release", "--filter", "PublicDataReplayTests/testPublicReplay"]
        manifest["command"] = command
        manifest["toolchain"] = subprocess.check_output(["swift", "--version"], text=True).strip()
        shutil.copyfile(Path(__file__), out / "runner.py")
        save()
        shutil.copyfile(out / "manifest.json", out / "registration.json")
        (out / "registration.sha256").write_text(sha(out / "registration.json") + "\n")
        env = {k: v for k, v in os.environ.items() if not k.startswith("NEUROEASE_")}
        env.update(PUBLIC_REPLAY_ROOT=str(root), PUBLIC_REPLAY_CONFIG="v2",
                   CLANG_MODULE_CACHE_PATH=str(out / "module-cache"), SWIFT_MODULECACHE_PATH=str(out / "module-cache"))
        run(command, out / "replay.log", env)
        for path in originals:
            require(sha(root / "inputs" / path.name) == manifest["inputs"][path.name], "Replay input drift")
            reference = control / "replay/bidsleep/v2/results" / (path.stem + "--v2.json")
            require(sha(reference) == registration["referenceTraces"]["bidsleep/" + path.name], "Reference drift")
            actual = load(root / "results" / reference.name)
            require([{k:v for k,v in t.items() if k != "diagnostic"} for t in actual] == load(reference),
                    "Diagnostic replay changed production trace")
        summary = summarize(root)
        synthetic_ticks = json.loads((root / "results/synthetic--synthetic-duration--v2.json").read_text())
        synthetic_counts = Counter(t["state"] for t in synthetic_ticks)
        require(synthetic_counts == {"Green": 40, "Yellow": 140}, "Synthetic production mechanism drift")
        require(all(0.2*t["diagnostic"]["hrScore"] <= 0.13 and
                    0.2*t["diagnostic"]["hrScore"]+0.1*t["diagnostic"]["elevatedScore"] > 0.13
                    for t in synthetic_ticks), "Synthetic channel eligibility drift")
        summary["syntheticProduction"] = dict(synthetic_counts)
        (out / "summary.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n")
        for name, expected in manifest["sourceHashes"].items():
            require(sha(out / "package/Tests/ControlReplay" / Path(name).name) == expected, "Source drift during run")
        manifest.update(status="PASS", unchangedPublicTraces=206, publicTicks=173981,
                        summaryHash=sha(out / "summary.json"))
        save()
        print(json.dumps(summary, indent=2, sort_keys=True))
    except BaseException as error:
        manifest.update(status="FAIL", error=repr(error))
        save()
        raise


if __name__ == "__main__":
    main()
