"""Replay exact v0.1.1 sources using the app's public-only harness and inputs.

No candidate support. Requires the retained app source and production public replay
archive; neither datasets nor participant outputs are copied into this repository.
"""
import argparse
from collections import Counter
from decimal import Decimal
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

REPO = Path(__file__).resolve().parents[1]
RELEASE = "a7a67175bfc71a1050c23cd24e01b544e605261e"
HARNESS = {
    "Tests/PublicDataReplay/ReplayTests.swift": "bdb6602fb8f9cf0e9d88f3676f732a1c52e1628f283daf57f0a9675746208c4b",
    "Tests/EngineFix4/Sources/ReplayActivityTimeline.swift": "8444786f6dca900b261f2da492f5e87059734f4461f0df2cbad08996887d89ad",
    "Tests/PhaseB/score_public.py": "b58a6a2056e99d2308b4b022c7cd8a2b571f250026f8db07883741de74384541",
    "Tests/PhaseB/stability.py": "3629d095abac409aa327e747cadeb3b7882f02efc750cd13de71739db2e336f2",
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def git(*args):
    return subprocess.check_output(["git", *args], cwd=REPO)


def load(path):
    return json.loads(path.read_text(), parse_float=Decimal)


def compare_ticks(value, original, actual):
    expected = list(range(math.ceil(value["start"] / 30) * 30,
                          math.ceil(value["end"] / 30) * 30, 30))
    require([t["time"] for t in actual] == expected, "Tick cadence/count mismatch")
    require(original == actual, "Exact field/numeric parity failed")


def run(command, log, env=None):
    with log.open("w") as stream:
        subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT,
                       env=env, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app-source", required=True, type=Path)
    parser.add_argument("--control-root", required=True, type=Path,
                        help="Original production public root containing mmash/v2 and bidsleep/v2")
    parser.add_argument("--output", required=True, type=Path,
                        help="New, nonexistent directory on mounted external scratch")
    args = parser.parse_args()
    app, control, output = (p.resolve() for p in
                            (args.app_source, args.control_root, args.output))
    scratch = Path("/Volumes/Lacie/AI-Scratch/codex")
    require(Path("/Volumes/Lacie").is_mount() and os.access(scratch, os.W_OK),
            "LaCie must be mounted and writable")
    require(output.is_relative_to(scratch) and not output.exists(),
            "Use a fresh task output directory under LaCie scratch")
    require(git("rev-parse", "v0.1.1").decode().strip() == RELEASE,
            "v0.1.1 tag does not resolve to the fixed release commit")
    for name, expected in HARNESS.items():
        require(sha(app / name) == expected, f"Harness drift: {name}")
    # This archive compiled 21 of the extracted core files. BaselineEngine was
    # intentionally absent because the original replay seeds baseline rows.
    originals = {}
    for line in git("show", f"{RELEASE}:SOURCE-PROVENANCE.md").decode().splitlines():
        cells = [cell.strip() for cell in line.split("|")]
        if len(cells) > 3 and re.fullmatch("[0-9a-f]{64}", cells[2]):
            originals[cells[1]] = cells[2]
    require(len(originals) == 22, "Unexpected release provenance manifest")
    archive_hashes = {}
    for cohort in ["mmash", "bidsleep"]:
        path = control / cohort / "build/source-hashes.json"
        linked = json.loads(path.read_text())
        for name, expected in originals.items():
            found = [v for k, v in linked.items() if k.endswith("/" + name)]
            require(found == ([] if name == "Engines/BaselineEngine.swift" else [expected]),
                    f"Archived linked source mismatch: {cohort}/{name}")
        archive_hashes[cohort] = sha(path)
    modes = json.loads((control / "build-modes.json").read_text())
    require(modes["v2"]["buildConfiguration"] == "Release" and
            modes["v2"]["DEBUG"] is False and
            modes["v2"]["engineVersion"] == "neuroease-2.0-engine-20261223",
            "Archive is not the production Release arm")

    output.mkdir()
    manifest = {"protocol": "PE-control-reproduction-1", "releaseCommit": RELEASE,
                "engine": "neuroease-2.0-engine-20261223",
                "scope": "Seeded research core replay, not public-session learning parity",
                "harnessHashes": HARNESS, "sourceHashes": {}, "inputs": {},
                "archiveSourceManifestHashes": archive_hashes,
                "runnerHash": sha(Path(__file__)),
                "referenceTraces": {}, "status": "INCOMPLETE"}
    manifest_path = output / "manifest.json"

    def save():
        manifest_path.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")

    save()
    try:
        # Compile unmodified release core sources in an isolated research test
        # target, preserving access to internal per-tick forensic snapshots.
        package = output / "package"
        target = package / "Tests/ControlReplay"
        target.mkdir(parents=True)
        names = git("ls-tree", "-r", "--name-only", RELEASE,
                    "Sources/PhysiologyEngine").decode().splitlines()
        for name in names:
            if name.endswith((".swift", ".xcprivacy")):
                data = git("show", f"{RELEASE}:{name}")
                (target / Path(name).name).write_bytes(data)
                manifest["sourceHashes"][name] = hashlib.sha256(data).hexdigest()
        replay = (app / "Tests/PublicDataReplay/ReplayTests.swift").read_text()
        old = ",UserProfile.self,NudgeEvent.self,DailyStateSummary.self"
        require(replay.count(old) == 1, "Unexpected replay schema")
        # These unrelated app models are unused by this direct engine replay.
        replay = replay.replace(old, "")
        (target / "ReplayTests.swift").write_text(replay)
        shutil.copyfile(app / "Tests/EngineFix4/Sources/ReplayActivityTimeline.swift",
                        target / "ReplayActivityTimeline.swift")
        manifest["generatedReplayHash"] = sha(target / "ReplayTests.swift")
        manifest["harnessAdaptation"] = "Remove three unused app-only schema models; no tick/input/output logic changes"
        (package / "Package.swift").write_text('''// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "ProductionControlReplay", platforms: [.macOS(.v15)],
    targets: [.testTarget(name: "ControlReplay", resources: [.copy("PrivacyInfo.xcprivacy")],
                         swiftSettings: [.define("CATCHUP_BENCH")])],
    swiftLanguageModes: [.v5])
''')
        manifest["toolchain"] = subprocess.check_output(["swift", "--version"], text=True).strip()
        manifest["os"] = subprocess.check_output(["sw_vers"], text=True).strip()
        manifest["metadataHashes"] = {}
        for cohort, name, count in [("mmash", "skipped", 4),
                                    ("bidsleep", "learning-only-nights", 47),
                                    ("bidsleep", "subjects", 47),
                                    ("bidsleep", "skipped", 0)]:
            path = control / cohort / (name + ".json")
            require(len(json.loads(path.read_text())) == count, "Archive eligibility count mismatch")
            manifest["metadataHashes"][cohort + "/" + name] = sha(path)
        cases = []
        for cohort, expected_counts in [
            ("mmash", {"own-day": 18, "population": 18}),
            ("bidsleep", {"population": 253, "bidsleep-multinight": 206}),
        ]:
            inputs = sorted((control / cohort / "v2/inputs").glob("*.json"))
            counts = Counter()
            subjects = set()
            for path in inputs:
                value = json.loads(path.read_text())
                require(value.get("dataset", "MMASH") == ("MMASH" if cohort == "mmash" else "BIDSleep"),
                        "Unexpected dataset")
                counts[value["scenario"]] += 1
                subjects.add(value["subject"])
                require(value["timezone"] and value["start"] < value["end"], "Invalid clock range")
                if cohort == "bidsleep":
                    require(all(s.get("hrv") is None and s.get("rmssd") is None
                                for s in value["samples"]), "BIDSleep must remain HR-only")
                reference = control / cohort / "v2/results" / (path.stem + "--v2.json")
                require(reference.is_file(), "Missing production reference trace")
                key = cohort + "/" + path.name
                manifest["inputs"][key] = sha(path)
                manifest["referenceTraces"][key] = sha(reference)
                root = output / "replay" / cohort / "v2"
                (root / "inputs").mkdir(parents=True, exist_ok=True)
                (root / "results").mkdir(exist_ok=True)
                shutil.copyfile(path, root / "inputs" / path.name)
                cases.append((key, path, reference, root / "results" / reference.name))
            require(dict(counts) == expected_counts, f"Scenario count mismatch: {cohort}")
            require(len(subjects) == (18 if cohort == "mmash" else 47), "Subject count mismatch")
        build = output / "build"
        command = ["swift", "test", "--build-system", "native", "--package-path", str(package), "--scratch-path",
                   str(build), "--cache-path", str(output / "cache"),
                   "--config-path", str(output / "config"),
                   "--security-path", str(output / "security"), "--disable-sandbox",
                   "-c", "release", "--filter", "PublicDataReplayTests/testPublicReplay"]
        manifest["command"] = command
        manifest["generatedPackageHash"] = sha(package / "Package.swift")
        shutil.copyfile(Path(__file__), output / "runner.py")
        save()  # Seal source/input/reference/build identities before any replay.
        (output / "registration.sha256").write_text(sha(manifest_path) + "\n")
        shutil.copyfile(manifest_path, output / "registration.json")
        for cohort in ["mmash", "bidsleep"]:
            env = dict(os.environ, PUBLIC_REPLAY_ROOT=str(output / "replay" / cohort / "v2"),
                       PUBLIC_REPLAY_CONFIG="v2",
                       CLANG_MODULE_CACHE_PATH=str(output / "module-cache"),
                       SWIFT_MODULECACHE_PATH=str(output / "module-cache"))
            # The fixed production constants cannot be selected by old overrides.
            env = {k: v for k, v in env.items() if not k.startswith("NEUROEASE_")}
            run(command, output / (cohort + ".log"), env)
        ticks = 0
        byte_equal = 0
        for key, inp, reference, result in cases:
            require(sha(inp) == manifest["inputs"][key], "Original input changed during run")
            require(sha(reference) == manifest["referenceTraces"][key], "Reference changed during run")
            copied = output / "replay" / key.split('/')[0] / "v2/inputs" / inp.name
            require(sha(copied) == manifest["inputs"][key], "Replay input changed during run")
            original, actual = load(reference), load(result)
            value = load(inp)
            try:
                compare_ticks(value, original, actual)
            except RuntimeError as error:
                raise RuntimeError(f"{key}: {error}; artifacts retained") from error
            ticks += len(actual)
            byte_equal += sha(reference) == sha(result)
        require(ticks == 494398, "Unexpected production-arm tick total")
        for name in ["score_public.py", "stability.py"]:
            shutil.copyfile(app / "Tests/PhaseB" / name, output / name)
        run([sys.executable, str(output / "score_public.py"), str(output / "replay"),
             "--output", str(output / "score.json")], output / "score.log")
        manifest.update(status="PASS", runs=len(cases), ticks=ticks,
                        exactFieldParity=len(cases), byteIdenticalTraces=byte_equal)
        save()
        print(json.dumps({k: manifest[k] for k in
                          ["status", "releaseCommit", "runs", "ticks", "exactFieldParity", "byteIdenticalTraces"]}))
    except BaseException as error:
        manifest.update(status="FAIL", error=str(error))
        save()
        raise


if __name__ == "__main__":
    main()
