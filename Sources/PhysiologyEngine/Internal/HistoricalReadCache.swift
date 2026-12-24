import Foundation

/// Read once per wake. Scalar indexes avoid repeated SwiftData fault/property access.
nonisolated final class HistoricalReadCache {
    struct Reading {
        let model: PhysiologicalSample, at: Date, arrivedAt:Date?, hr: Double?, hrv: Double?, moving: Bool?, hour: Int
    }
    let samples: [PhysiologicalSample], baselines: [BaselineSegment], sleep: [SleepData]
    private let readings: [Reading], hrs: [Reading], hrvs: [Reading], walking: [Reading]
    private var walkingMemo:(String,Double)?, elevatedMemo:(String,Double)?
    init(samples:[PhysiologicalSample],baselines:[BaselineSegment],sleep:[SleepData]) {
        self.samples=samples;self.baselines=baselines;self.sleep=sleep
        let sorted=samples.map { Reading(model:$0,at:$0.timestamp,arrivedAt:$0.arrivedAt,hr:$0.heartRate,hrv:$0.hrv,moving:$0.isMoving,hour:Calendar.current.component(.hour,from:$0.timestamp)) }.sorted{$0.at < $1.at}
        readings=sorted;hrs=sorted.filter{$0.hr != nil};hrvs=sorted.filter{$0.hrv != nil};walking=sorted.filter{$0.hr != nil && $0.moving == true}
    }
    private func bounds(_ items:[Reading],_ start:Date,_ end:Date)->Range<Int> {
        func search(_ date:Date,_ inclusive:Bool)->Int {
            var lo=0,hi=items.count
            while lo<hi {let mid=(lo+hi)/2;if items[mid].at < date || (inclusive && items[mid].at == date) {lo=mid+1}else{hi=mid}}
            return lo
        }
        return search(start,false)..<search(end,true)
    }
    func samples(since start:Date,through end:Date,reverse:Bool,requireHR:Bool)->[PhysiologicalSample] {
        let list=requireHR ? hrs:readings;let range=bounds(list,start,end)
        return reverse ? list[range].reversed().map(\.model):list[range].map(\.model)
    }
    func latestArrival(since start:Date,through end:Date)->Date? {
        readings[bounds(readings,start,end)].filter{AssessmentEvidence.isValidReading($0.hr) || AssessmentEvidence.isValidReading($0.hrv)}.compactMap(\.arrivedAt).max()
    }
    func latestHR(at end:Date)->Date? {hrs[bounds(hrs,.distantPast,end)].reversed().first{AssessmentEvidence.isValidReading($0.hr ?? 0)}?.at}
    func latestHRV(at end:Date)->Date? {hrvs[bounds(hrvs,.distantPast,end)].reversed().prefix(100).first{AssessmentEvidence.isValidReading($0.hrv)}?.at}
    // Monotonic sliding indices for the two evaluation windows; reset if a probe rewinds.
    private lazy var sleepDates=sleep.map{($0.date,$0)}.sorted{$0.0>$1.0}
    private var sleepMemo:(Date,Date,[SleepData])?
    func sleepRecords(since start:Date,before end:Date)->[SleepData] {
        if let memo=sleepMemo,memo.0==start && memo.1==end {return memo.2}
        let value=sleepDates.filter{$0.0>=start && $0.0<end}.map{$0.1};sleepMemo=(start,end,value);return value
    }
    private var windows:[Int:(Date,Int,Int)]=[:]
    func metrics(at now:Date,window:Int)->(averageHR:Double,averageHRV:Double,hrvSlope:Double,hrSlope:Double,hrSampleCount:Int,hrvSampleCount:Int,latestHRVTimestamp:Date?)? {
        let cutoff=now.addingTimeInterval(-Double(window))
        var (prior,lo,hi)=windows[window] ?? (.distantPast,0,0)
        if now<prior {lo=0;hi=0};prior=now
        while lo<readings.count && readings[lo].at<cutoff {lo+=1}
        hi=max(hi,lo);while hi<readings.count && readings[hi].at<=now {hi+=1}
        windows[window]=(prior,lo,hi)
        let values=readings[lo..<hi].reversed()
        let hr=values.compactMap{$0.hr}.filter{AssessmentEvidence.isValidReading($0)}
        let hrv=values.compactMap{$0.hrv}.filter{AssessmentEvidence.isValidReading($0)}
        guard !hr.isEmpty else{return nil}
        func slope(_ hrv:Bool)->Double {
            let pairs=values.compactMap{r->(Double,Double)? in
                guard let v=hrv ? r.hrv:r.hr,AssessmentEvidence.isValidReading(v) else{return nil}
                return (r.at.timeIntervalSince1970,v)
            }
            guard pairs.count>=2 else{return 0}
            let mx=pairs.reduce(0){$0+$1.0}/Double(pairs.count),my=pairs.reduce(0){$0+$1.1}/Double(pairs.count)
            var covariance=0.0,variance=0.0
            for (x,y) in pairs {covariance+=(x-mx)*(y-my);variance+=(x-mx)*(x-mx)}
            return variance>0 ? covariance/variance:0
        }
        return (hr.reduce(0,+)/Double(hr.count),hrv.isEmpty ? 0:hrv.reduce(0,+)/Double(hrv.count),slope(true),slope(false),hr.count,hrv.count,values.first{AssessmentEvidence.isValidReading($0.hrv)}?.at)
    }
    private func normalized(_ value:Double,_ mean:Double,_ spread:Double)->Double {
        guard let z=SignalStandardization.zScore(value:value,mean:mean,spread:spread,signal:.heartRate) else{return 0}
        return max(0,min(1,z/3))
    }
    func walkingScore(at now:Date)->Double {
        guard !walking.isEmpty else{return 0}
        let start=Calendar.current.date(byAdding:.day,value:-7,to:now)!,range=bounds(walking,start,now),recent=bounds(walking,max(start,now.addingTimeInterval(-7200)),now)
        let key="\(range):\(recent)"
        if let memo=walkingMemo,memo.0==key{return memo.1}
        let values=walking[range].reversed().compactMap(\.hr),latest=walking[recent].reversed().compactMap(\.hr)
        guard !values.isEmpty && !latest.isEmpty else{walkingMemo=(key,0);return 0}
        let mean=values.reduce(0,+)/Double(values.count),spread=sqrt(values.map{pow($0-mean,2)}.reduce(0,+)/Double(values.count))
        let value=normalized(latest.reduce(0,+)/Double(latest.count),mean,spread);walkingMemo=(key,value);return value
    }
    /// Compatibility for frozen historical comparison engines. Production passes
    /// the active scale explicitly through the overload below.
    func elevatedScore(at now:Date,baseline:Double)->Double {
        let range=bounds(hrs,now.addingTimeInterval(-3600),now),key="legacy:\(range):\(baseline)"
        if let memo=elevatedMemo,memo.0==key{return memo.1}
        let values=hrs[range].compactMap(\.hr)
        let spread=sqrt(values.map{pow($0-baseline,2)}.reduce(0,+)/Double(max(values.count,1)))
        let duration=ElevatedHRDuration.seconds(hrs[range].compactMap { r in r.hr.map { (r.at,$0) } },threshold:baseline+spread,start:now.addingTimeInterval(-3600),end:now)
        let value=min(1,duration/1800);elevatedMemo=(key,value);return value
    }
    func elevatedScore(at now:Date,baseline:Double,scale:Double)->Double {
        let range=bounds(hrs,now.addingTimeInterval(-3600),now),key="\(range):\(baseline):\(scale)"
        if let memo=elevatedMemo,memo.0==key{return memo.1}
        let values=hrs[range].compactMap(\.hr)
        let spread=sqrt(values.map{pow($0-baseline,2)}.reduce(0,+)/Double(max(values.count,1)))
        let threshold:Double
        threshold=baseline+spread
        let duration=ElevatedHRDuration.seconds(hrs[range].compactMap { r in r.hr.map { (r.at,$0) } },threshold:threshold,start:now.addingTimeInterval(-3600),end:now)
        let value=min(1,duration/1800);elevatedMemo=(key,value);return value
    }
}

nonisolated enum CatchUpEngineVersion {
    static let current="neuroease-2.0-engine-20261223"
    // Fix 8 adds validation metadata only. Earlier checkpoints have the same runtime schema.
    static let previous = "neuroease-fix7"
}
