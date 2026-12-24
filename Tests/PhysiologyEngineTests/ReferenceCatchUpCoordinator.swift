// Test-only frozen source oracle; identifiers renamed to coexist. No formulas changed.
@testable import PhysiologyEngine
import Foundation
import SwiftData
import OSLog

nonisolated final class ReferenceCatchUpCoordinator {
    // The watermark survives a partially committed repair. Older ticks can
    // replace snapshots but can never become eligible for a second nudge.
    private struct Archive: Codable {
        struct Checkpoint: Codable { let time: Date, data: Data }
        struct Reading: Codable, Hashable {
            let time: Date, hr: UInt64?, hrv: UInt64?, moving: Bool?
        }
        var fallbackStart:Date? = nil
        var watermark: Date
        var checkpoints: [Checkpoint] = []
        var readings: Set<Reading> = []
        var asleep:Set<SleepIntervalHistory.Interval>? = nil
        struct SleepRepair:Codable {let observedAt:Date,checkpointAt:Date,through:Date}
        var sleepRepair:SleepRepair? = nil
    }

    /// Same repair transactions, but evaluation-only reconstruction keeps the
    /// durable live decision state byte-for-byte while its progress is resumable.
    private struct StoredState:Codable {
        let cursor:Date?,checkpoint:Data?,archive:Data?,version:String?
        let strain:Double,band:String?,strainAt:Date?,published:String,stateAt:Date,hrvAt:Date?
        let recovered:Bool,recoveryAt:Date?,created:Date,updated:Date
        init(_ s:RiskEngineState) {
            cursor=s.lastEvaluatedAt;checkpoint=s.catchUpCheckpoint;archive=s.rewindArchive;version=s.checkpointEngineVersion
            strain=s.strainScore;band=s.strainBandRawValue;strainAt=s.lastStrainUpdateTime;published=s.currentRiskState
            stateAt=s.lastStateTimestamp;hrvAt=s.lastHRVTimestamp;recovered=s.didRecoverFromStrainToday
            recoveryAt=s.lastRecoveryResetDate;created=s.createdAt;updated=s.updatedAt
        }
        func restore(_ s:RiskEngineState) {
            s.lastEvaluatedAt=cursor;s.catchUpCheckpoint=checkpoint;s.rewindArchive=archive;s.checkpointEngineVersion=version
            s.strainScore=strain;s.strainBandRawValue=band;s.lastStrainUpdateTime=strainAt;s.currentRiskState=published
            s.lastStateTimestamp=stateAt;s.lastHRVTimestamp=hrvAt;s.didRecoverFromStrainToday=recovered
            s.lastRecoveryResetDate=recoveryAt;s.createdAt=created;s.updatedAt=updated
        }
    }

    var contextEvents:[ContextAllowanceEvent]=[]
    var activityEvidenceSource="unspecified"
    var contextObservedAt:Date? = nil

    static func evaluationGapStart(context:ModelContext,target:Date) throws -> Date? {
        let maximum=target.addingTimeInterval(-7*86400)
        var raw=FetchDescriptor<PhysiologicalSample>(predicate:#Predicate{$0.timestamp >= maximum && $0.timestamp <= target},sortBy:[SortDescriptor(\.timestamp)])
        raw.fetchLimit=1
        guard let first=try context.fetch(raw).first else {return nil}
        var query=FetchDescriptor<RiskEngineEvaluation>(predicate:#Predicate{$0.timestampEvaluation <= target},sortBy:[SortDescriptor(\RiskEngineEvaluation.timestampEvaluation,order:.reverse)])
        query.fetchLimit=64
        var last:Date?
        while last == nil {
            let rows=try context.fetch(query)
            last=rows.first{$0.source != "backfill"}?.timestampEvaluation
            if last != nil || rows.count < 64 {break}
            query.fetchOffset=(query.fetchOffset ?? 0)+64
        }
        let start=max(maximum,last ?? first.timestamp)
        return target.timeIntervalSince(start)>300 ? start:nil
    }

    struct Result {
        let ticks: Int, snapshots: Int
        let completed: Bool
        let cursor: Date?
        let seconds: Double
        let droppedBefore: Date?
        var wallSeconds:Double=0
        var suspendedSeconds:Double=0
        var cpuSeconds:Double=0
        var cancelled:Bool=false
        var phases:[String:Double]=[:]
    }
    final class Cancellation: @unchecked Sendable {
        private let lock=NSLock();private var value=false
        var cancelled:Bool {get {lock.lock();defer{lock.unlock()};return value} set {lock.lock();value=newValue;lock.unlock()}}
    }
    enum Failure: Error { case incompatibleCheckpoint }
    private final class Clock { var date: Date; init(_ date: Date) {self.date=date} }
    private let container: ModelContainer
    var asleepHistory:SleepIntervalHistory? = nil
    var sleepUnavailableReason:String? = nil
    var sleepUnavailablePeriods:[SleepUnavailablePeriod]=[]
    var signals = DaySignalHistory()
    private let activity: (Date) async -> EngineActivity
    private var running=false
    var onCurrent: ((Data,[ReferenceRiskDecisionSnapshot],Bool) throws -> Void)?
    var afterTick:(()->Void)?
    var beforeCommit: (() throws -> Void)?  // Inject failure in test; no default side effect.

    init(container: ModelContainer, activity: @escaping (Date) async -> EngineActivity) {
        self.container=container;self.activity=activity
    }
    /// A shared entry point for foreground, HealthKit delivery and BG refresh.
    /// Work commits in small atomic chunks. Cancellation/expiry stops at a committed cursor.
    func resume(at wake: Date, budgetSeconds: Double=20, maxTicks: Int=2880,
                chunkSize: Int=256, cancellation: Cancellation?=nil, clock:CatchUpTiming=CatchUpTiming(), reconstructEvaluationGap:Bool=false) async throws -> Result {
        guard !running else {return .init(ticks:0,snapshots:0,completed:false,cursor:nil,seconds:0,droppedBefore:nil)}
        running=true;defer{running=false}
        let timing=clock
        let log=Logger(subsystem:"com.threensofts.PhysiologyEngine",category:"CatchUp")
        let signpost=OSLog(subsystem:"com.threensofts.PhysiologyEngine",category:"CatchUp")
        let sid=OSSignpostID(log:signpost)
        os_signpost(.begin,log:signpost,name:"CatchUpChunk",signpostID:sid)
        log.info("chunk start wake=\(wake.timeIntervalSince1970,privacy:.public)")
        defer {os_signpost(.end,log:signpost,name:"CatchUpChunk",signpostID:sid)}
        var phases:[String:Double]=[:]
        func cancelled()->Bool {cancellation?.cancelled == true || Task.isCancelled}
        func remaining()->Double {max(0,budgetSeconds)-timing.elapsed().active}
        let model=ModelContext(container);model.autosaveEnabled=false
        let state: RiskEngineState
        if let old=try model.fetch(FetchDescriptor<RiskEngineState>()).first { state=old }
        else { state=RiskEngineState();model.insert(state) }
        let target=Date(timeIntervalSince1970:floor(wake.timeIntervalSince1970/30)*30)
        var lower=target.addingTimeInterval(-86400)
        if state.versionRepairSource == "reconstructed",let progress=state.evaluationReconstructionProgress {
            try PropertyListDecoder().decode(StoredState.self,from:progress).restore(state)
        }
        let originalCheckpoint=state.catchUpCheckpoint
        let storedCursor=state.lastEvaluatedAt ?? state.lastStrainUpdateTime
        let epochChanged = (state.persistenceRepairEpoch ?? 0) < 1
        let versionChanged = state.versionRepairStart == nil &&
            (epochChanged || state.checkpointEngineVersion != CatchUpEngineVersion.current) &&
            (state.checkpointEngineVersion != nil || storedCursor != nil)
        var startingReconstruction=false
        if reconstructEvaluationGap && !versionChanged && state.versionRepairStart == nil && state.evaluationReconstructionCompletedAt == nil && !cancelled() && remaining()>0.25 {
            if let start=try Self.evaluationGapStart(context:model,target:target) {
                lower=Date(timeIntervalSince1970:Foundation.floor(start.timeIntervalSince1970/30)*30)
                state.evaluationReconstructionLiveState=try PropertyListEncoder().encode(StoredState(state))
                state.versionRepairSource="reconstructed";startingReconstruction=true
            } else if try model.fetchCount(FetchDescriptor<PhysiologicalSample>())>0 {
                state.evaluationReconstructionCompletedAt=wake
                try model.save() // Metadata only; healthy cadence needs no historical job.
            }
        }
        let reconstructing=state.versionRepairSource == "reconstructed"
        if reconstructing,let start=state.versionRepairStart {lower=start}
        let replayTarget=reconstructing ? (state.versionRepairEnd ?? target):target
        let startingRepair=versionChanged || startingReconstruction
        var versionSeed:Archive.Checkpoint?
        if startingRepair {
            if let data=state.rewindArchive,let old=try? PropertyListDecoder().decode(Archive.self,from:data) {
                versionSeed=old.checkpoints.filter{$0.time <= lower}.last
            }
            state.versionRepairStart=lower;state.versionRepairEnd=target
            state.strainScore=0;state.strainBandRawValue=nil
            state.currentRiskState="Green";state.lastStateTimestamp=lower.addingTimeInterval(-30)
            state.lastHRVTimestamp=nil;state.didRecoverFromStrainToday=false;state.lastRecoveryResetDate=nil
            state.lastStrainUpdateTime=lower.addingTimeInterval(-30);state.lastEvaluatedAt=lower.addingTimeInterval(-30)
            state.catchUpCheckpoint=nil;state.rewindArchive=nil
        }
        let repairLower=state.versionRepairStart
        let repairEnd=state.versionRepairEnd
        let initial=state.lastEvaluatedAt ?? state.lastStrainUpdateTime ?? Calendar.current.startOfDay(for:target).addingTimeInterval(-30)
        let floor=repairLower?.addingTimeInterval(-30) ?? lower
        let dropped=initial < floor ? floor:nil
        var cursor=Date(timeIntervalSince1970:Foundation.floor(max(initial,floor).timeIntervalSince1970/30)*30)
        if storedCursor == nil && cursor >= target { cursor=target.addingTimeInterval(-30) }
        var committedCursor=startingRepair ? storedCursor:state.lastEvaluatedAt
        var committedData=startingRepair ? originalCheckpoint:state.catchUpCheckpoint
        func result(ticks:Int,saved:Int,complete:Bool,dropped:Date?)->Result {
            let elapsed=timing.elapsed()
            return Result(ticks:ticks,snapshots:saved,completed:complete,cursor:committedCursor,
                seconds:elapsed.active,droppedBefore:dropped,wallSeconds:elapsed.wall,
                suspendedSeconds:elapsed.suspended,cpuSeconds:elapsed.cpu,cancelled:cancelled(),phases:phases)
        }
        phases["contextActive"]=timing.elapsed().active
        if cancelled() || remaining()<=0.25 {model.rollback();return result(ticks:0,saved:0,complete:false,dropped:dropped)}
        let clock=Clock(cursor)
        let suite="PhysiologyEngine.CatchUp."+UUID().uuidString
        guard let defaults=UserDefaults(suiteName:suite) else {fatalError("Isolated worker defaults unavailable")}
        defer{defaults.removePersistentDomain(forName:suite)}
        let unavailablePeriods=self.sleepUnavailablePeriods.filter{$0.end>(repairLower ?? lower) && $0.start<=target}
        let worker=ReferenceRiskEngine(modelContext:model,now:{clock.date},defaults:defaults,activityProvider:activity,deferredWrites:true)
        worker.signals = signals
        worker.asleepHistory=asleepHistory
        worker.sleepUnavailableReason=sleepUnavailableReason
        worker.sleepUnavailablePeriods=unavailablePeriods
        if asleepHistory==nil || sleepUnavailableReason != nil || !unavailablePeriods.isEmpty {
            log.notice("sleepContext=unavailable/fallback reason=\(self.sleepUnavailableReason ?? (unavailablePeriods.first?.reason ?? "sleep_context_not_available"),privacy:.public)")
        }
        worker.contextEvents=contextEvents
        worker.activityEvidenceSource=activityEvidenceSource;worker.contextObservedAt=contextObservedAt
        worker.deferModelWrites=true
        worker.suppressHistoricalDelivery=true
        worker.persistSnapshots = !reconstructing
        worker.evaluationSourceOverride = reconstructing ? "reconstructed":nil
        if let checkpoint=state.catchUpCheckpoint {try worker.restoreRuntime(checkpoint,checkpointThrough:cursor)}
        else if let versionSeed {
            // Only a checkpoint at/before the window is eligible; never seed the
            // past from the current, future-dated accumulated state.
            do {try worker.restoreRuntime(versionSeed.data,checkpointThrough:versionSeed.time);phases["versionRepairCheckpointSeed"]=1}
            catch {phases["versionRepairColdSeed"]=1}
        } else if startingRepair {phases["versionRepairColdSeed"]=1}
        phases["restoreActive"]=timing.elapsed().active
        if cancelled() || remaining()<=0.25 {model.rollback();return result(ticks:0,saved:0,complete:false,dropped:dropped)}
        let from=(repairLower ?? lower).addingTimeInterval((asleepHistory==nil || sleepUnavailableReason != nil || !unavailablePeriods.isEmpty) ? -29*86400:-8*86400)
        let samples=try model.fetch(FetchDescriptor<PhysiologicalSample>(predicate:#Predicate {$0.timestamp >= from && $0.timestamp <= wake}))
        worker.historicalInputs=HistoricalReadCache(samples:samples,baselines:try model.fetch(FetchDescriptor<BaselineSegment>()),sleep:try model.fetch(FetchDescriptor<SleepData>()))
        var archive = try state.rewindArchive.map {
            try PropertyListDecoder().decode(Archive.self, from: $0)
        } ?? Archive(watermark: startingRepair ? max(storedCursor ?? target,target):cursor)
        let seen = Set(samples.compactMap { sample -> Archive.Reading? in
            guard sample.timestamp > (repairLower ?? lower) else { return nil }
            return .init(time: sample.timestamp, hr: sample.heartRate?.bitPattern,
                         hrv: sample.hrv?.bitPattern, moving: sample.isMoving)
        })
        if asleepHistory==nil || sleepUnavailableReason != nil || !unavailablePeriods.isEmpty {
            let first=(asleepHistory==nil || sleepUnavailableReason != nil) ? cursor.addingTimeInterval(30):unavailablePeriods.map(\.start).filter{$0<=target}.min()
            if let first {archive.fallbackStart=min(archive.fallbackStart ?? first,first)}
        }
        let highWater = archive.watermark
        archive.checkpoints.removeAll { $0.time < (repairLower ?? lower) }
        if archive.checkpoints.isEmpty {
            archive.checkpoints.append(.init(time: cursor, data: try worker.runtimeCheckpoint()))
        } else if target >= cursor, let oldest = archive.checkpoints.first?.time {
            let rawChanged = seen.symmetricDifference(archive.readings)
                .lazy.map(\.time).filter { $0 > oldest && $0 <= initial }.min()
            var sleepChanged:Date?
            if EngineFeatureFlags.sleepAwareBaseline,asleepHistory != nil,sleepUnavailableReason==nil {
                let spans=Set(asleepHistory?.intervals ?? [])
                let prior=archive.asleep ?? []
                var changedSpans=spans.symmetricDifference(prior)
                if EngineFeatureFlags.sleepEpisodeCap {
                    // A late bridging span can make the preceding gap part of an episode.
                    // Rewind from changed episode starts, not merely the new asleep label.
                    let oldEpisodes=Set(SleepIntervalHistory(Array(prior)).episodes)
                    let newEpisodes=Set(asleepHistory?.episodes ?? [])
                    changedSpans.formUnion(newEpisodes.symmetricDifference(oldEpisodes))
                }
                sleepChanged=changedSpans.filter{$0.end>oldest && $0.start<=initial}
                    .map{max($0.start,oldest.addingTimeInterval(0.000001))}.min()
            } else {sleepChanged=nil}
            if let fallback=archive.fallbackStart,asleepHistory != nil,sleepUnavailableReason==nil,!unavailablePeriods.contains(where:{$0.start<=fallback && fallback<$0.end}) {
                sleepChanged=[sleepChanged,max(fallback,oldest.addingTimeInterval(0.000001))].compactMap{$0}.min()
                archive.fallbackStart=nil
            }
            let changed=[rawChanged,sleepChanged].compactMap{$0}.min()
            if let changed, let checkpoint = archive.checkpoints.last(where: { $0.time < changed }) {
                cursor = checkpoint.time
                clock.date = cursor
                try worker.restoreRuntime(checkpoint.data,checkpointThrough:checkpoint.time)
                archive.checkpoints.removeAll { $0.time > cursor }
                phases["rewoundTicks"] = initial.timeIntervalSince(cursor) / 30
                if sleepChanged != nil, EngineFeatureFlags.sleepContextRepair {
                    archive.sleepRepair = .init(observedAt:wake,checkpointAt:cursor,through:max(highWater,initial))
                    phases["sleepRepairRewoundTicks"] = initial.timeIntervalSince(cursor) / 30
                }
            }
        }
        // Fetch persisted rows before inserting replacements. Delete only the
        // prefix replaced by each transaction, even if expiration interrupts it.
        let repairStart = cursor
        let repairRows:[RiskSnapshot]
        if let repairLower,let repairEnd {
            repairRows=try model.fetch(FetchDescriptor<RiskSnapshot>(predicate:#Predicate{$0.timestamp >= repairLower && $0.timestamp <= repairEnd},sortBy:[SortDescriptor(\.timestamp)]))
        } else {repairRows=[]}
        let protectedTimes=Set(repairRows.filter{$0.catchUp != true && $0.engineVersion == CatchUpEngineVersion.current && (!epochChanged || $0.publishedState != nil)}.map(\.timestamp))
        let stale:[RiskSnapshot]
        if repairLower != nil {
            stale=reconstructing ? []:repairRows.filter{$0.timestamp > repairStart && ($0.catchUp == true || $0.engineVersion != CatchUpEngineVersion.current || (epochChanged && $0.publishedState == nil))}
        } else {
            stale = cursor < highWater ? try model.fetch(FetchDescriptor<RiskSnapshot>(
                predicate: #Predicate { $0.timestamp > repairStart && $0.timestamp <= highWater },sortBy:[SortDescriptor(\.timestamp)])) : []
        }
        let evaluationEnd=repairEnd ?? max(highWater,replayTarget)
        let evaluationRows = try model.fetch(FetchDescriptor<RiskEngineEvaluation>(
            predicate:#Predicate{$0.timestampEvaluation > repairStart && $0.timestampEvaluation <= evaluationEnd},sortBy:[SortDescriptor(\.timestampEvaluation)]))
        let protectedEvaluationTimes=Set(evaluationRows.filter{$0.source == "live" && $0.engineVersion == CatchUpEngineVersion.current}.map(\.timestampEvaluation))
        let staleEvaluations=repairLower == nil ? (cursor < highWater ? evaluationRows:evaluationRows.filter{$0.source == "reconstructed"}):evaluationRows.filter{$0.source != "live" || $0.engineVersion != CatchUpEngineVersion.current}
        // Capture values before inserts/upserts can touch their managed objects.
        let auditSnapshots = archive.sleepRepair != nil && EngineFeatureFlags.sleepContextRepair ? stale.map {
            SleepHistoryRepair.Point(time:$0.timestamp,state:$0.publishedState ?? $0.riskState,strain:$0.strainScore,source:$0.catchUp.map{$0 ? "catchUp":"live"},engineVersion:$0.engineVersion)
        }:[]
        let auditEvaluations = archive.sleepRepair != nil && EngineFeatureFlags.sleepContextRepair ? staleEvaluations.map {
            SleepHistoryRepair.Point(time:$0.timestampEvaluation,state:$0.publishedState,strain:nil,source:$0.source,engineVersion:$0.engineVersion,auditData:$0.auditData)
        }:[]
        var auditCursor=cursor
        var replacedEvaluations=0
        try worker.seedEvaluationCadence(through:cursor)
        var replaced = 0
        phases["preloadActive"]=timing.elapsed().active
        var ticks=0,saved=0,chunk=0
        var latestData=state.catchUpCheckpoint
        var currentAssessed=false
        var hadSleepRepairSource=false
        func commitChunk() throws -> Bool {
            if repairLower != nil {
                for case let row as RiskSnapshot in model.insertedModelsArray where protectedTimes.contains(row.timestamp) {model.delete(row)}
                for case let row as RiskEngineEvaluation in model.insertedModelsArray where protectedEvaluationTimes.contains(row.timestampEvaluation) {model.delete(row)}
            }
            while replaced < stale.count && stale[replaced].timestamp <= cursor {
                model.delete(stale[replaced])
                replaced += 1
            }
            while replacedEvaluations < staleEvaluations.count && staleEvaluations[replacedEvaluations].timestampEvaluation <= cursor {
                model.delete(staleEvaluations[replacedEvaluations]);replacedEvaluations += 1
            }
            if let repair=archive.sleepRepair, EngineFeatureFlags.sleepContextRepair {
                let end=min(cursor,repair.through),start=auditCursor
                if end>start {
                    let encoder=JSONEncoder()
                    let repaired=worker.forensicSnapshots.filter{$0.timestamp>start && $0.timestamp<=end}.map {
                        SleepHistoryRepair.Point(time:$0.timestamp,state:$0.statePostSmoothing,strain:$0.strainAfter,source:"repaired",engineVersion:CatchUpEngineVersion.current)
                    }
                    let record=SleepHistoryRepair(observedAt:repair.observedAt,start:start,end:end,checkpointAt:repair.checkpointAt,engineVersion:CatchUpEngineVersion.current,
                        originalSnapshots:try encoder.encode(auditSnapshots.filter{$0.time>start && $0.time<=end}),
                        originalEvaluations:try encoder.encode(auditEvaluations.filter{$0.time>start && $0.time<=end}),
                        repairedTicks:try encoder.encode(repaired))
                    if state.sleepHistoryRepairs == nil { state.sleepHistoryRepairs=[] }
                    state.sleepHistoryRepairs?.append(record)
                    phases["sleepRepairCommittedTicks",default:0] += Double(repaired.count)
                }
                auditCursor=cursor
                if cursor>=repair.through { archive.sleepRepair=nil }
            }
            archive.watermark = max(highWater, cursor)
            archive.readings = seen.filter { $0.time <= cursor }
            if EngineFeatureFlags.sleepAwareBaseline,let asleepHistory,sleepUnavailableReason==nil {archive.asleep=Set(asleepHistory.intervals)}
            state.rewindArchive = try PropertyListEncoder().encode(archive)
            worker.flushPersistentState()
            latestData=try worker.runtimeCheckpoint()
            if EngineFeatureFlags.exportProvenance,let data=latestData {
                let id=EvaluationAudit.checkpointID(data)
                for case let row as RiskEngineEvaluation in model.insertedModelsArray {
                    guard var audit=EvaluationAudit.decode(row.auditData) else{continue}
                    audit.checkpointID=id;audit.checkpointThrough=cursor;audit.checkpointScope="committed_chunk_end"
                    row.auditData=audit.encode()
                }
            }
            state.lastEvaluatedAt=cursor;state.catchUpCheckpoint=latestData;state.checkpointEngineVersion=CatchUpEngineVersion.current
            if reconstructing {
                guard let live=state.evaluationReconstructionLiveState else {throw Failure.incompatibleCheckpoint}
                let finished=cursor >= (repairEnd ?? target)
                state.evaluationReconstructionProgress=finished ? nil:try PropertyListEncoder().encode(StoredState(state))
                try PropertyListDecoder().decode(StoredState.self,from:live).restore(state)
                if finished {
                    state.versionRepairStart=nil;state.versionRepairEnd=nil;state.versionRepairSource=nil
                    state.evaluationReconstructionLiveState=nil;state.evaluationReconstructionCompletedAt=wake
                    phases["evaluationReconstructionComplete"]=1
                }
            } else if let repairEnd,cursor >= repairEnd {state.versionRepairStart=nil;state.versionRepairEnd=nil;state.persistenceRepairEpoch=1}
            do {
                try beforeCommit?()
                guard !cancelled() else{model.rollback();return false}
                try model.save()
                committedCursor=cursor;committedData=latestData
                if EngineFeatureFlags.exportProvenance,let data=latestData {worker.auditSeedCheckpointID=EvaluationAudit.checkpointID(data);worker.auditSeedCheckpointThrough=cursor}
            } catch {model.rollback();throw error}
            return true
        }
        while cursor < replayTarget && ticks < maxTicks && !cancelled() {
            // Reserve room for the final save and hand-off. OS expiry can cancel earlier.
            if remaining()<=0.25 {break}
            clock.date=cursor.addingTimeInterval(30)
            worker.isCatchUpEvaluation=clock.date < target || clock.date <= highWater
            let previous=worker.forensicSnapshots.last?.timestamp
            if let repair=archive.sleepRepair {
                worker.evaluationSourceOverride = EngineFeatureFlags.sleepContextRepair && clock.date<=repair.through ? "repaired":(reconstructing ? "reconstructed":nil)
                hadSleepRepairSource=true
            } else if hadSleepRepairSource {
                worker.evaluationSourceOverride=reconstructing ? "reconstructed":nil
                hadSleepRepairSource=false
            }
            await worker.computeRiskState()
            let assessed=worker.forensicSnapshots.last?.timestamp == clock.date && previous != clock.date
            if assessed {saved+=1}
            if clock.date == target && clock.date > highWater {currentAssessed=assessed}
            cursor=clock.date;ticks+=1;chunk+=1
            if cursor.timeIntervalSince(archive.checkpoints.last?.time ?? cursor) >= 600 {
                archive.checkpoints.append(.init(time: cursor, data: try worker.runtimeCheckpoint()))
            }
            afterTick?()
            #if DEBUG && os(iOS) && !CATCHUP_BENCH
            if ticks == 3, let probe = CatchUpProbe.current { await probe.fire() }
            #endif
            if cancelled() {break}
            if chunk >= max(1,chunkSize) || cursor == replayTarget || ticks == maxTicks {
                guard try commitChunk() else{break}
                chunk=0
                await Task.yield()
            }
        }
        if cancelled() {
            // Only previously committed chunks survive expiration; no partial
            // evaluation, smoothing history or snapshot can advance the cursor.
            model.rollback();cursor=committedCursor ?? initial;latestData=committedData
            currentAssessed=false
        } else if chunk>0 {
            if !(try commitChunk()) {cursor=committedCursor ?? initial;latestData=committedData;currentAssessed=false}
        }
        phases["committedActive"]=timing.elapsed().active
        let complete=cursor >= replayTarget && !cancelled()
        if complete && !reconstructing, let latestData {try onCurrent?(latestData,worker.forensicSnapshots,currentAssessed)}
        let elapsed=timing.elapsed()
        log.info("chunk end ticks=\(ticks,privacy:.public) wall=\(elapsed.wall,privacy:.public) active=\(elapsed.active,privacy:.public) suspended=\(elapsed.suspended,privacy:.public) cursor=\(committedCursor?.timeIntervalSince1970 ?? 0,privacy:.public) cancelled=\(cancelled(),privacy:.public) completed=\(complete,privacy:.public)")
        return result(ticks:ticks,saved:saved,complete:complete && !reconstructing,dropped:dropped)
    }
}
