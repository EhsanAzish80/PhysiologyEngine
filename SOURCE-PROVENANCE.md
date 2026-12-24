# Engine source provenance

Decision reference: package 0.1.1; the machine identifier is retained in code for checkpoint compatibility. Clean source extraction, no app Git history or datasets.

Source adaptations remove the baseline HealthKit convenience and RiskState colour property, and provide an explicit HighOverridePolicy initializer for older Swift toolchains. Decision formulas, checkpoint and catch-up code are unchanged.

| Source | Original SHA-256 | Package SHA-256 | Adaptation |
|---|---|---|---|
| Engines/ActivityHistory.swift | 07c15cd75ac94df11983bd40b346d10f6de168236c2620f0869f7cba1e797752 | 07c15cd75ac94df11983bd40b346d10f6de168236c2620f0869f7cba1e797752 | Byte-identical |
| Engines/BaselineEngine.swift | d676caba37a8632617b650e708324cb45d4594bc482a556e385f3e2abdc68447 | a329d63f0de9196a9f74b8f5eba9b34d6d17a22b69ab28eb2f7bb9eb9ad2d6d2 | Removed app-only automatic HealthKit refresh convenience; explicit refresh algorithm unchanged; package-neutral header/log metadata |
| Engines/CatchUpCoordinator.swift | 4fe6b7d0abc602c3e55ca98a90b35d0f31d2730f246a4d5652ede003cb038be2 | 6a24dbddba9d1a19e83cccae380c10978c7293da3a38a9b5cfa71f85295abc18 | Package-neutral header/log/ephemeral-suite metadata only |
| Engines/CatchUpTiming.swift | 23b21ac84e6defbfdb7daebc19b7babb80ae724928ed39057cee52a2c953d7d9 | 23b21ac84e6defbfdb7daebc19b7babb80ae724928ed39057cee52a2c953d7d9 | Byte-identical |
| Engines/DaySignalHistory.swift | 5c85913a36bef5ad39af0e49dcb84253d858710eb1c6deeb301af3dd3ed1d80f | 5c85913a36bef5ad39af0e49dcb84253d858710eb1c6deeb301af3dd3ed1d80f | Byte-identical |
| Engines/ElevatedHRDuration.swift | 5002f3532df62fbe3b4d073c684500dc6363653c3069af7e1f3008daf2c364cf | 5002f3532df62fbe3b4d073c684500dc6363653c3069af7e1f3008daf2c364cf | Byte-identical |
| Engines/EngineSafeguards.swift | 036ec8eaf713f7de66de81884ce421428c5a79eb27280b00b9a994a70d7039a3 | 0eb628404dc6d65ef32def03abfa7d2a1430d63c17b0eb7720965e54045e5fc8 | Package-neutral header/log/ephemeral-suite metadata only |
| Engines/HighOverridePolicy.swift | e78c65fae7ca51365ed6d0ab015346a8b0a2fa380a1f104a10304a800d048d89 | 2ea8dba7a3e7da3fa1f49fd7d8e75442be07790eb7d7525af803ab58a60326d2 | Explicit variant initializer; no decision change |
| Engines/HistoricalReadCache.swift | a8b8b37e8f681f3efa334b9e2bcdde2ceb80909e3aac85eaba7b4e71a34ce766 | a8b8b37e8f681f3efa334b9e2bcdde2ceb80909e3aac85eaba7b4e71a34ce766 | Byte-identical |
| Engines/RiskEngine.swift | af25c2063f014ef3e95e01d1c6e11d3a282d40562b6c03840def68438d29d8ad | db1a32281642729cf534641406cf422f8b5e27ba97cee14a5f06df03370b90f2 | Package-neutral header/log/ephemeral-suite metadata only |
| Engines/RollingWindowManager.swift | b1141b34d479b0b49c8787559e364a67697fa986f54e9c1ff8898f3cbe43c579 | d2119ca2e94b1997a507e1c6b01086481f95036b8a58fb2604aabbfe4020f44b | Package-neutral header/log/ephemeral-suite metadata only |
| Engines/StrainBandPolicy.swift | f1b2ebb718c84bb99713889513459a5b7913699308d7a0f53c68d88fce206e3c | f1b2ebb718c84bb99713889513459a5b7913699308d7a0f53c68d88fce206e3c | Byte-identical |
| Engines/StrainRecoveryPolicy.swift | de243aa611571c8eea2740a294fce8bce25642c988662d54359fb92fb87888d6 | de243aa611571c8eea2740a294fce8bce25642c988662d54359fb92fb87888d6 | Byte-identical |
| Models/PhysiologicalSample.swift | fb182173b9674805619544c801bf59752d622859a9d696a3d48020f464896e68 | 44985f71378a96009a9c3aa22a162785bb569d77d6c48e3c1f1dc1fbdf5398cd | Package-neutral header and corrected SDNN comments only |
| Models/BaselineSegment.swift | bf783cb4c674866100c10c0b7ff4de508be3f4b57141e52c0382a82d25e45b93 | a1b4c24897c56eeb174c4874ab7983718252be84a48fda163834cec0a25aad9a | Package-neutral header/log/ephemeral-suite metadata only |
| Models/RiskEngineState.swift | e67336d169187cd153c5935b00b6777564185c83aeeb8e3339f234096276edbd | cd7adf37ad16d92755f2f7d9c438354ae4f5cecf419b140de2c243ba2092dc3e | Package-neutral header/log/ephemeral-suite metadata only |
| Models/RiskEngineEvaluation.swift | 1773414d59e686d1dc88872ae8a29536b9b68673e3e7d3b648e79a625ced034b | 4d4996fa3f6efe494d50aa0907a78c1ba68562bae06b6e32bea1f8147dc8fffc | Package-neutral header/log/ephemeral-suite metadata only |
| Models/RiskSnapshot.swift | 97539f37986b4ad436323d540d5200d2bc129c2a261611cb366d9c53db9e2d55 | e33717826e23339bce69d4a1507134a05eedee4fb39cc89fe65a83b617846df5 | Package-neutral header/log/ephemeral-suite metadata only |
| Models/SleepData.swift | d9ece5c3b69275d19c9950342901e2629891f6cf876aa44267f3139e8dccdb2d | 9a5f3490b6b9c607afd5917ac16f3879bf1c2666045e37b23564427b060d82a3 | Package-neutral header/log/ephemeral-suite metadata only |
| Models/RiskState.swift | 78bbc281d37d3e618f3178f73d6a81469723312f3533ed64f156cd5a7abedc00 | 5dadd74556cd07dbbfad44a1b180c97e68952ac040ca817792d685b54dcd5d73 | Removed SwiftUI import and presentation-only color property; package-neutral header/log metadata |
| Utilities/Diagnostics.swift | 2a753f30510d276f3a21c73728a1dd6b7d26f370f7092592e0fc485f7c8103ac | 14f2fceba4c28ba83f12c7428e3d89376b6beb8c5493f2388ce2bcd049db572c | Package-neutral header/log/ephemeral-suite metadata only |
| Utilities/PhysiologicalSampleIngestion.swift | 514c27c16be4ba9a27678f93eab0f3c9f74eaad61cc8534e403beb2f842b193f | 514c27c16be4ba9a27678f93eab0f3c9f74eaad61cc8534e403beb2f842b193f | Byte-identical |

Compatibility adaptation in v0.1.1: HighOverridePolicy has an explicit variant initializer for Swift 6.3 and earlier. It assigns the same default and changes no decision formula.

Version 0.1.2 neutralizes source-header, logging-subsystem and temporary UUID suite labels. These mechanical metadata edits change source hashes but not decision formulas, persistent schema, checkpoint/version strings or evaluation behavior. Historical release/reference identities remain fixed for reproduction; existing release tags are not rewritten.
