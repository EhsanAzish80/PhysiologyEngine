import Foundation

nonisolated struct ActivityHistory {
    struct Step {let start:Date,end:Date,count:Double}
    struct Workout {let start:Date,end:Date}
    var signals = DaySignalHistory()
    var heartReadings: [Date] = []
    var asleep:SleepIntervalHistory? = nil
    let steps:[Step]?
    let workouts:[Workout]?
    var evidenceSource:String="unspecified"
    var observedAt:Date? = nil
    var sleepUnavailableReason:String? = nil
    var sleepUnavailablePeriods:[SleepUnavailablePeriod]=[]
    func state(at now:Date)->EngineActivity {
        let cutoff=now.addingTimeInterval(-600)
        let counts=steps.map{$0.filter{$0.start<=now && $0.end>cutoff && $0.end<=now}.map(\.count)}
        let count=workouts.map{$0.filter{$0.start<=now && $0.end>cutoff}.count}
        return ActivityEvidence(stepCounts:counts,workoutCount:count,worn:heartReadings.contains { $0 >= cutoff && $0 <= now }).state
    }
}

/// Accepted production behavior. Historical controls live exclusively under Tests/PhaseB/Controls.
nonisolated enum EngineFeatureFlags {
    static let sleepAwareBaseline=true
    static let sleepEpisodeCap=true
    static let sleepStrainRelease=true
    static let sleepContextRepair=true
    static let perSegmentReadiness=true
    static let exportProvenance=true
    static let contextAllowance=true
    static let baselineVersion="sleep-aware-pooled-sdnn-edge10-v1-night-floor6-b3-per-segment-b4"
}

nonisolated struct SleepIntervalHistory:Sendable {
    struct Interval:Codable,Hashable,Sendable {let start:Date;let end:Date}
    let intervals:[Interval]
    private let edges:[Date]
    let episodes:[Interval]
    init(_ input:[Interval]) {
        var merged:[Interval]=[]
        for span in input.filter({$0.end>$0.start}).sorted(by:{$0.start<$1.start}) {
            if let last=merged.last,span.start<=last.end {merged[merged.count-1] = .init(start:last.start,end:max(last.end,span.end))}
            else {merged.append(span)}
        }
        intervals=merged;edges=merged.flatMap{[$0.start,$0.end]}.sorted()
        var joined:[Interval]=[]
        for span in merged {
            if let last=joined.last,span.start.timeIntervalSince(last.end)<=1200 {joined[joined.count-1] = .init(start:last.start,end:max(last.end,span.end))}
            else {joined.append(span)}
        }
        episodes=joined
    }
    func isInSleepEpisode(at date:Date)->Bool {
        var lo=0,hi=episodes.count
        while lo<hi {let mid=(lo+hi)/2;if episodes[mid].start<=date {lo=mid+1}else{hi=mid}}
        return lo>0 && date<episodes[lo-1].end
    }
    func isAsleep(at date:Date)->Bool {
        var lo=0,hi=intervals.count
        while lo<hi {let mid=(lo+hi)/2;if intervals[mid].start<=date {lo=mid+1}else{hi=mid}}
        return lo>0 && date<intervals[lo-1].end
    }
    func isAdmissionEdge(at date:Date)->Bool {
        var lo=0,hi=edges.count
        while lo<hi {let mid=(lo+hi)/2;if edges[mid]<date {lo=mid+1}else{hi=mid}}
        return [lo-1,lo].contains {index in edges.indices.contains(index) && abs(edges[index].timeIntervalSince(date))<=600}
    }
    static func clockSegment(_ date:Date,calendar:Calendar = .current)->String {
        switch calendar.component(.hour,from:date) {case 6..<12:return "Morning";case 12..<18:return "Midday";case 18..<24:return "Evening";default:return "Night"}
    }
    func baselineSegment(at date:Date,calendar:Calendar = .current)->String {
        if isAsleep(at:date){return "Night"}
        let clock=Self.clockSegment(date,calendar:calendar)
        return clock=="Night" ? "Evening":clock
    }
}

/// Shared admission/calibration policy; no log transform or sleep publication cap.
nonisolated enum SleepAwareBaselinePolicy {
    struct Reading {let date:Date;let hr,hrv:Double?;let stationary:Bool}
    struct Parameters {let segment:String;let hr,hrSpread,hrv,hrvSpread:Double;let hrCount,hrvCount,days:Int}
    static func valid(_ value:Double?)->Bool {value.map{$0.isFinite && $0>0} ?? false}
    static func robust(_ values:[Double],floor:Double)->(Double,Double) {
        func median(_ v:[Double])->Double {let s=v.sorted();return s.count%2==1 ? s[s.count/2]:(s[s.count/2-1]+s[s.count/2])/2}
        let center=median(values);return(center,max(floor,1.4826*median(values.map{abs($0-center)})))
    }
    static func build(_ readings:[Reading],sleep:SleepIntervalHistory,calendar:Calendar = .current)->[Parameters] {
        var groups:[String:[Reading]]=[:]
        for row in readings {
            guard !sleep.isAdmissionEdge(at:row.date) else{continue}
            if sleep.isAsleep(at:row.date) {groups["Night",default:[]].append(row)}
            else {
                let segment=SleepIntervalHistory.clockSegment(row.date,calendar:calendar)
                if segment != "Night" && row.stationary {groups[segment,default:[]].append(row)}
            }
        }
        let awake=groups.filter{$0.key != "Night"}.values.flatMap{$0}.compactMap(\.hrv).filter{valid($0)}
        return ["Night","Morning","Midday","Evening"].compactMap {segment in
            let rows=groups[segment] ?? [],hr=rows.compactMap(\.hr).filter{valid($0)}
            let hrv=segment=="Night" ? rows.compactMap(\.hrv).filter{valid($0)}:awake
            let days=Set(rows.filter{valid($0.hr) || valid($0.hrv)}.map{calendar.startOfDay(for:$0.date)}).count
            guard hr.count>=20,hrv.count>=3,days>=3 else{return nil}
            let h=robust(hr,floor:3),v=robust(hrv,floor:5)
            let spread:Double
            if segment=="Night" {
                let readings=rows.compactMap{r -> NightHRSpreadPolicy.Reading? in guard let hr=r.hr,valid(hr) else{return nil};return .init(date:r.date,hr:hr)}
                spread=NightHRSpreadPolicy.spread(original:h.1,groups:NightHRSpreadPolicy.groups(readings,calendar:calendar))
            } else {spread=h.1}
            return .init(segment:segment,hr:h.0,hrSpread:spread,hrv:v.0,hrvSpread:v.1,hrCount:hr.count,hrvCount:hrv.count,days:days)
        }
    }
    static func hrMarginEligible(average:Double,median:Double)->Bool {average-median>=15}
    static func hrEligible(z:Double,average:Double,median:Double)->Bool {z.isFinite && z>3 && hrMarginEligible(average:average,median:median)}
}

/// Notification-driven state: one read at startup, writes only on dirty/ack edges.
/// No clean-wake query. A delivery during an awaited slice cannot be acknowledged
/// by that older slice; a failed/expired slice leaves the persisted marker set.
@MainActor final class SleepContextChangeState {
    static let key="ne.sleepContextDirty"
    private(set) var isDirty:Bool
    private var generation:UInt64=0
    private let persist:(Bool)->Void
    init(load:()->Bool,persist:@escaping(Bool)->Void) {
        self.isDirty=load();self.persist=persist
    }
    convenience init(defaults:UserDefaults = .standard) {
        self.init(load:{defaults.bool(forKey:Self.key)},persist:{dirty in
            if dirty {defaults.set(true,forKey:Self.key)}
            else {defaults.removeObject(forKey:Self.key)}
        })
    }
    func mark() {
        generation &+= 1
        if !isDirty {isDirty=true;persist(true)}
    }
    func ticket()->UInt64? {isDirty ? generation:nil}
    func complete(_ ticket:UInt64?,committed:Bool) {
        guard committed,let ticket,isDirty,ticket==generation else{return}
        isDirty=false;persist(false)
    }
}

/// B3 experiments only change the HR scale of an already admitted Night baseline.
nonisolated enum NightHRSpreadPolicy {
    struct Reading {let date:Date,hr:Double}
    struct Components {let within:Double,between:Double,nights:Int}
    static func groups(_ readings:[Reading],calendar:Calendar = .current)->[[Double]] {
        let grouped=Dictionary(grouping:readings.filter{$0.hr.isFinite && $0.hr>0}) {row in
            let day=calendar.startOfDay(for:row.date)
            let noon=calendar.date(bySettingHour:12,minute:0,second:0,of:row.date)!
            return row.date<noon ? calendar.date(byAdding:.day,value:-1,to:day)!:day
        }
        return grouped.keys.sorted().map{grouped[$0]!.map(\.hr)}
    }
    static func median(_ values:[Double])->Double {
        let a=values.sorted(),i=a.count/2
        return a.count%2==1 ? a[i]:(a[i-1]+a[i])/2
    }
    static func components(_ input:[[Double]])->Components? {
        let groups=input.map{$0.filter{$0.isFinite && $0>0}}.filter{!$0.isEmpty}
        guard !groups.isEmpty else{return nil}
        let medians=groups.map(median)
        let residuals=zip(groups,medians).flatMap{rows,center in rows.map{$0-center}}
        let within=SleepAwareBaselinePolicy.robust(residuals,floor:3).1
        let mean=medians.reduce(0,+)/Double(medians.count)
        let variance=medians.count>1 ? medians.reduce(0){$0+($1-mean)*($1-mean)}/Double(medians.count-1):0
        return .init(within:within,between:variance.squareRoot(),nights:groups.count)
    }
    static func spread(original:Double,groups:[[Double]])->Double {max(original,6)}
}
