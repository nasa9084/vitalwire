import Foundation

/// A Health sample, read by the app and handed over without HealthKit types
public struct HealthSample: Equatable, Sendable {
    public var start: Date
    public var end: Date
    /// In the metric's unit. For sleep, the sample's length in seconds
    public var value: Double
    /// Where the sample came from, such as "Apple Watch"
    public var sourceName: String
    /// HKCategoryValueSleepAnalysis raw value, for sleep samples
    public var sleepStage: Int?

    public init(start: Date, end: Date, value: Double, sourceName: String, sleepStage: Int? = nil) {
        self.start = start
        self.end = end
        self.value = value
        self.sourceName = sourceName
        self.sleepStage = sleepStage
    }
}

/// An hour of a daily total, as HealthKit's statistics add it up (overlapping iPhone and Watch samples counted once)
public struct HourlyBucket: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var sum: Double

    public init(start: Date, end: Date, sum: Double) {
        self.start = start
        self.end = end
        self.sum = sum
    }
}

public enum AttributeKey {
    public static let source = "health.source"
    public static let sleepStage = "health.sleep.stage"
}

public enum SleepStage {
    /// HKCategoryValueSleepAnalysis raw values
    public static func name(_ raw: Int) -> String {
        switch raw {
        case 0: return "in_bed"
        case 1: return "asleep"
        case 2: return "awake"
        case 3: return "core"
        case 4: return "deep"
        case 5: return "rem"
        default: return "unknown"
        }
    }
}

public enum PointBuilder {
    /// One point per sample, at the sample's end
    public static func points(for metric: HealthMetric, samples: [HealthSample], includeSource: Bool) -> [DataPoint] {
        samples.map { sample in
            var attributes: [Attribute] = []
            if metric.kind == .sleep {
                attributes.append(Attribute(AttributeKey.sleepStage, SleepStage.name(sample.sleepStage ?? -1)))
            }
            if includeSource, !sample.sourceName.isEmpty {
                attributes.append(Attribute(AttributeKey.source, sample.sourceName))
            }
            let value = metric.kind == .sleep ? sample.end.timeIntervalSince(sample.start) : sample.value
            return DataPoint(attributes: attributes, time: sample.end, value: value)
        }
    }

    public static func otlpMetric(_ metric: HealthMetric, points: [DataPoint]) -> Metric {
        Metric(name: metric.metricName, description: metric.description, unit: metric.unit, kind: metric.otlpKind, points: points)
    }
}

/// Daily totals as a cumulative sum: for each hour, the total from local midnight to the end of that hour.
/// It drops back to 0 at midnight (each day has its own start time), so Prometheus' increase() works on it.
/// A sample that syncs late (from the Watch) shows up in the next points' totals, so the day's total comes out right
public enum DailyTotals {
    /// How long to wait after an hour ends before sending it, so the Watch has time to sync
    public static let settleDelay: TimeInterval = 30 * 60

    /// The latest hour boundary whose hour can be sent now
    public static func sendableEnd(now: Date, calendar: Calendar) -> Date {
        let settled = now.addingTimeInterval(-settleDelay)
        return calendar.dateInterval(of: .hour, for: settled)?.start ?? settled
    }

    /// Where to start reading hourly sums so the running totals are right: local midnight of the day
    /// that holds the first point to send
    public static func queryStart(after: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: after)
    }

    /// Points for the hours that end after `after` and no later than `until`. `buckets` must start at
    /// local midnight of their first day (see queryStart) and be in order
    public static func points(buckets: [HourlyBucket], after: Date, until: Date, calendar: Calendar) -> [DataPoint] {
        var result: [DataPoint] = []
        var day: Date?
        var total = 0.0
        for bucket in buckets.sorted(by: { $0.start < $1.start }) where bucket.end <= until {
            let bucketDay = calendar.startOfDay(for: bucket.start)
            if bucketDay != day {
                day = bucketDay
                total = 0
            }
            total += bucket.sum
            if bucket.end > after {
                result.append(DataPoint(startTime: bucketDay, time: bucket.end, value: total))
            }
        }
        return result
    }
}

public enum Batching {
    /// Splits points into requests of at most `limit` points, keeping their order
    public static func chunks<T>(_ items: [T], limit: Int) -> [[T]] {
        let size = max(1, limit)
        return stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
    }
}
