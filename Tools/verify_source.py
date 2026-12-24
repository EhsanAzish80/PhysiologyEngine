"""Verify the extraction hashes and prevent app/data dependencies entering the SDK."""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
count = 0
for line in (root / "SOURCE-PROVENANCE.md").read_text().splitlines():
    if not line.startswith("| ") or " | " not in line:
        continue
    cells = [c.strip() for c in line.strip("|").split("|")]
    if len(cells) != 4 or not cells[0].endswith(".swift"):
        continue
    path = root / "Sources/PhysiologyEngine/Internal" / Path(cells[0]).name
    actual = hashlib.sha256(path.read_bytes()).hexdigest()
    assert actual == cells[2], f"Core source changed: {path.name}; re-validate and document deliberately"
    count += 1
assert count == 22
for name in ["RiskEngine", "CatchUpCoordinator"]:
    oracle = (root / "Tests/PhysiologyEngineTests" / f"Reference{name}.swift").read_text()
    oracle = oracle.split("@testable import PhysiologyEngine\n", 1)[1]
    names = ["RiskEngine", "CatchUpCoordinator", "RiskDecisionSnapshot", "MonitoringMode", "SleepStrainReleasePolicy", "CurrentLoadEvidence"]
    oracle = re.sub(r"\bReference(" + "|".join(names) + r")\b", r"\1", oracle)
    assert oracle == (root / "Sources/PhysiologyEngine/Internal" / f"{name}.swift").read_text(), f"Frozen oracle drift: {name}"
for path in (root / "Sources").rglob("*.swift"):
    text = path.read_text()
    for forbidden in ["import HealthKit", "import SwiftUI", "import UIKit", "import WatchKit", "import StoreKit", "URLSession", "api.openai.com", "output/private-exports", "output/datasets"]:
        assert forbidden not in text, f"Unexpected app/service dependency in {path}"
print(f"Verified {count} core source hashes; no app UI, HealthKit, purchase or network dependency")
