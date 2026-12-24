# Engine source provenance

Decision version: `neuroease-2.0-engine-20261223`. Clean source extraction, no app Git history or datasets.

Source adaptations remove the baseline HealthKit convenience and RiskState colour property, and provide an explicit HighOverridePolicy initializer for older Swift toolchains. Decision formulas, checkpoint and catch-up code are unchanged.

| Source | Original SHA-256 | Package SHA-256 | Adaptation |
|---|---|---|---|
| Engines/ActivityHistory.swift | 07c15cd75ac94df11983bd40b346d10f6de168236c2620f0869f7cba1e797752 | 07c15cd75ac94df11983bd40b346d10f6de168236c2620f0869f7cba1e797752 | Byte-identical |
| Engines/BaselineEngine.swift | d676caba37a8632617b650e708324cb45d4594bc482a556e385f3e2abdc68447 | 322c6f91e02dc260e12301a74cb91969061fdca58889bbb7a21fd4ce5cbbb08d | Removed app-only automatic HealthKit refresh convenience; explicit refresh algorithm unchanged |
| Engines/CatchUpCoordinator.swift | 4fe6b7d0abc602c3e55ca98a90b35d0f31d2730f246a4d5652ede003cb038be2 | 4fe6b7d0abc602c3e55ca98a90b35d0f31d2730f246a4d5652ede003cb038be2 | Byte-identical |
| Engines/CatchUpTiming.swift | 23b21ac84e6defbfdb7daebc19b7babb80ae724928ed39057cee52a2c953d7d9 | 23b21ac84e6defbfdb7daebc19b7babb80ae724928ed39057cee52a2c953d7d9 | Byte-identical |
| Engines/DaySignalHistory.swift | 5c85913a36bef5ad39af0e49dcb84253d858710eb1c6deeb301af3dd3ed1d80f | 5c85913a36bef5ad39af0e49dcb84253d858710eb1c6deeb301af3dd3ed1d80f | Byte-identical |
| Engines/ElevatedHRDuration.swift | 5002f3532df62fbe3b4d073c684500dc6363653c3069af7e1f3008daf2c364cf | 5002f3532df62fbe3b4d073c684500dc6363653c3069af7e1f3008daf2c364cf | Byte-identical |
| Engines/EngineSafeguards.swift | 036ec8eaf713f7de66de81884ce421428c5a79eb27280b00b9a994a70d7039a3 | 036ec8eaf713f7de66de81884ce421428c5a79eb27280b00b9a994a70d7039a3 | Byte-identical |
| Engines/HighOverridePolicy.swift | e78c65fae7ca51365ed6d0ab015346a8b0a2fa380a1f104a10304a800d048d89 | 2ea8dba7a3e7da3fa1f49fd7d8e75442be07790eb7d7525af803ab58a60326d2 | Explicit variant initializer; no decision change |
| Engines/HistoricalReadCache.swift | a8b8b37e8f681f3efa334b9e2bcdde2ceb80909e3aac85eaba7b4e71a34ce766 | a8b8b37e8f681f3efa334b9e2bcdde2ceb80909e3aac85eaba7b4e71a34ce766 | Byte-identical |
| Engines/RiskEngine.swift | af25c2063f014ef3e95e01d1c6e11d3a282d40562b6c03840def68438d29d8ad | af25c2063f014ef3e95e01d1c6e11d3a282d40562b6c03840def68438d29d8ad | Byte-identical |
| Engines/RollingWindowManager.swift | b1141b34d479b0b49c8787559e364a67697fa986f54e9c1ff8898f3cbe43c579 | b1141b34d479b0b49c8787559e364a67697fa986f54e9c1ff8898f3cbe43c579 | Byte-identical |
| Engines/StrainBandPolicy.swift | f1b2ebb718c84bb99713889513459a5b7913699308d7a0f53c68d88fce206e3c | f1b2ebb718c84bb99713889513459a5b7913699308d7a0f53c68d88fce206e3c | Byte-identical |
| Engines/StrainRecoveryPolicy.swift | de243aa611571c8eea2740a294fce8bce25642c988662d54359fb92fb87888d6 | de243aa611571c8eea2740a294fce8bce25642c988662d54359fb92fb87888d6 | Byte-identical |
| Models/PhysiologicalSample.swift | fb182173b9674805619544c801bf59752d622859a9d696a3d48020f464896e68 | fb182173b9674805619544c801bf59752d622859a9d696a3d48020f464896e68 | Byte-identical |
| Models/BaselineSegment.swift | bf783cb4c674866100c10c0b7ff4de508be3f4b57141e52c0382a82d25e45b93 | bf783cb4c674866100c10c0b7ff4de508be3f4b57141e52c0382a82d25e45b93 | Byte-identical |
| Models/RiskEngineState.swift | e67336d169187cd153c5935b00b6777564185c83aeeb8e3339f234096276edbd | e67336d169187cd153c5935b00b6777564185c83aeeb8e3339f234096276edbd | Byte-identical |
| Models/RiskEngineEvaluation.swift | 1773414d59e686d1dc88872ae8a29536b9b68673e3e7d3b648e79a625ced034b | 1773414d59e686d1dc88872ae8a29536b9b68673e3e7d3b648e79a625ced034b | Byte-identical |
| Models/RiskSnapshot.swift | 97539f37986b4ad436323d540d5200d2bc129c2a261611cb366d9c53db9e2d55 | 97539f37986b4ad436323d540d5200d2bc129c2a261611cb366d9c53db9e2d55 | Byte-identical |
| Models/SleepData.swift | d9ece5c3b69275d19c9950342901e2629891f6cf876aa44267f3139e8dccdb2d | d9ece5c3b69275d19c9950342901e2629891f6cf876aa44267f3139e8dccdb2d | Byte-identical |
| Models/RiskState.swift | 78bbc281d37d3e618f3178f73d6a81469723312f3533ed64f156cd5a7abedc00 | ba21902fc5bdbdfb2493987f1fb67cd448800b665626cb6162eae998158e2f11 | Removed SwiftUI import and presentation-only color property |
| Utilities/Diagnostics.swift | 2a753f30510d276f3a21c73728a1dd6b7d26f370f7092592e0fc485f7c8103ac | 2a753f30510d276f3a21c73728a1dd6b7d26f370f7092592e0fc485f7c8103ac | Byte-identical |
| Utilities/PhysiologicalSampleIngestion.swift | 514c27c16be4ba9a27678f93eab0f3c9f74eaad61cc8534e403beb2f842b193f | 514c27c16be4ba9a27678f93eab0f3c9f74eaad61cc8534e403beb2f842b193f | Byte-identical |

Compatibility adaptation in v0.1.1: HighOverridePolicy has an explicit variant initializer for Swift 6.3 and earlier. It assigns the same default and changes no decision formula.
