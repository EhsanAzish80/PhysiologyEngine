# Contributing

Open an issue or pull request with a reproducible problem, expected behavior and synthetic test inputs. Do not attach health exports, participant identifiers, private recordings, derived private graphs or live stores. See [SECURITY](SECURITY.md) for sensitive reports.

Keep the core provider-independent. HealthKit integration belongs in a separate optional product. Preserve raw SDNN, missing-data semantics, measurement/availability times, single-writer checkpoints and published-state provenance. A test using missing evidence must never manufacture Calm.

Use Swift 6.2+ and the supported Apple SDKs. From the repository root:

```sh
python3 Tools/verify_source.py
python3 Tools/check_documentation.py
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Tools -p test_reproduce_public_control.py
TZ=UTC swift test
TZ=America/New_York swift test
TZ=UTC swift test -c release
```

CI also exercises Chicago, Los Angeles and Istanbul, the synthetic example and supported Apple-platform builds. Compilation is not physical-device or clinical validation. The full public replay runner needs external prepared public inputs and its pinned original harness; CI deliberately does not download research datasets.

The `.spi.yml` documentation target follows the [Swift Package Index manifest format](https://swiftpackageindex.com/swiftpackageindex/spimanifest/documentation/spimanifest/commonusecases). Adding the file does not establish successful hosted indexing; verify the index build after publication.

The current source hashes and renamed frozen oracle establish extraction identity; they do not prove the algorithm independently correct. A deliberate core change needs a reviewed diff, decision-version/migration assessment, provenance manifest update and registered controls under the [validation plan](Documentation/PROSPECTIVE-VALIDATION.md). Do not bypass CI or regenerate the oracle simply to conceal a regression. Independent golden JSON coverage is planned to replace the extraction lock as described in the [roadmap](Documentation/INTEGRATOR-ROADMAP.md).

Include test evidence and known failures in a pull request. Describe a decision change separately from API, performance, comment or logging changes. No release or clinical claims follow automatically from a passing test suite.
