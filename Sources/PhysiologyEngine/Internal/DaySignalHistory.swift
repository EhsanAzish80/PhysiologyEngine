import Foundation

/// One observation per day for baseline purposes. Respiratory observations
/// must fall inside an asleep interval. Assign evening sleep to the next morning.
nonisolated struct DaySignalHistory: Sendable {
    struct Sample: Codable, Sendable {
        let start, end, available: Double
        var value: Double? = nil
    }
    struct Input: Codable, Sendable {
        let rest, breathing, sleep: [Sample]
    }
    struct Scores: Sendable {
        var resting: Double?
        var respiration: Double?
    }
    private var changes: [(Double, Scores)] = []
    private let calendar: Calendar

    init(_ input: Input = Input(rest: [], breathing: [], sleep: []),
         since: Date = Date(), through: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        typealias Entry = (day: Date, available: Double, value: Double)
        func day(_ seconds: Double) -> Date {
            calendar.startOfDay(for: Date(timeIntervalSince1970: seconds))
        }
        let rest: [Entry] = input.rest.compactMap { s in
            guard let v = s.value, v.isFinite, v > 0 else { return nil }
            return (day(s.start), max(s.available,s.end), v)
        }.sorted { $0.available < $1.available }
        let sleep = input.sleep.sorted { $0.start < $1.start }
        var spans = ArraySlice(sleep)
        var respiration = [Entry]()
        for s in input.breathing.sorted(by: { $0.start < $1.start }) {
            guard let v = s.value, v.isFinite, v > 0 else { continue }
            while let first = spans.first, first.end <= s.start { spans.removeFirst() }
            let overlap = spans.prefix { $0.start <= s.start }.filter { $0.end > s.start && $0.end >= s.end }
            guard let known = overlap.map({ max($0.available,$0.end) }).min() else { continue }
            let at = Date(timeIntervalSince1970: s.start)
            let night = calendar.component(.hour,from:at) >= 18 ? calendar.date(byAdding:.day,value:1,to:at)! : at
            respiration.append((calendar.startOfDay(for:night), max(s.available,s.end,known), v))
        }
        func median(_ values: [Double]) -> Double {
            let ordered = values.sorted(), i = values.count/2
            return values.count % 2 == 1 ? ordered[i] : (ordered[i-1]+ordered[i])/2
        }
        func score(_ entries: [Entry], on date: Date, at time: Double, days: Int, floor: Double) -> Double? {
            let start = calendar.date(byAdding:.day,value:-days,to:date)!
            let valid = entries.filter { $0.day >= start && $0.day <= date && $0.available <= time }
            var grouped = Dictionary(grouping:valid,by: { $0.day })
            guard let current = grouped.removeValue(forKey:date), grouped.count >= 3 else { return nil }
            func daily(_ rows: [Entry]) -> Double {
                days == 7 ? rows.last!.value : median(rows.map { $0.value })
            }
            let history = grouped.values.map(daily)
            let center = median(history)
            let spread = max(floor,1.4826 * median(history.map { abs($0-center) }))
            return min(1,max(0,(daily(current)-center)/(3*spread)))
        }
        var date = calendar.startOfDay(for:since)
        while date <= through {
            let next = calendar.date(byAdding:.day,value:1,to:date)!
            let start = date.timeIntervalSince1970, end = min(next.timeIntervalSince1970,through.timeIntervalSince1970.nextUp)
            let times = (rest + respiration).filter { $0.day <= date && $0.available < end && $0.available >= start }.map { $0.available }
            for t in Set(times+[start]).sorted() {
                let scores = Scores(resting:score(rest,on:date,at:t,days:7,floor:3),
                                    respiration:score(respiration,on:date,at:t,days:28,floor:1))
                changes.append((t,scores))
            }
            date = next
        }
    }
    func at(_ time: Date) -> Scores {
        guard let pair = changes.last(where: { $0.0 <= time.timeIntervalSince1970 }),
              calendar.isDate(Date(timeIntervalSince1970:pair.0),inSameDayAs:time) else { return Scores() }
        return pair.1
    }
}
