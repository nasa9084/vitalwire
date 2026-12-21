import Foundation
import HealthKit
import VitalCore

/// Reads Health data and hands it over as VitalCore values
final class HealthReader: @unchecked Sendable {
    static let shared = HealthReader()
    let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Asks for read access. The system sheet shows only types not asked about before,
    /// and never tells the app what the user chose
    func requestAuthorization(ids: [String]) async throws {
        let types = Set(ids.compactMap { HealthTypes.sampleType(for: $0) as HKObjectType? })
        guard !types.isEmpty else { return }
        try await store.requestAuthorization(toShare: [], read: types)
    }

    /// Samples added since `anchor` (all samples when nil) that end on or after `since`, at most `limit`
    func samples(id: String, after anchor: HKQueryAnchor?, since: Date, limit: Int) async throws -> (samples: [HealthSample], anchor: HKQueryAnchor?) {
        guard let type = HealthTypes.sampleType(for: id) else { return ([], anchor) }
        let unit = HealthTypes.unit(for: id)
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil, options: [])
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKAnchoredObjectQuery(type: type, predicate: predicate, anchor: anchor, limit: limit) { _, samples, _, newAnchor, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let converted: [HealthSample] = (samples ?? []).compactMap { sample in
                    let source = sample.sourceRevision.source.name
                    if let quantity = sample as? HKQuantitySample, let unit {
                        return HealthSample(start: quantity.startDate, end: quantity.endDate,
                                            value: quantity.quantity.doubleValue(for: unit), sourceName: source)
                    }
                    if let category = sample as? HKCategorySample {
                        return HealthSample(start: category.startDate, end: category.endDate,
                                            value: category.endDate.timeIntervalSince(category.startDate),
                                            sourceName: source, sleepStage: category.value)
                    }
                    return nil
                }
                continuation.resume(returning: (converted, newAnchor))
            }
            store.execute(query)
        }
    }

    /// Hourly sums from `from` (local midnight) to `to`, with every hour present (0 when nothing was recorded).
    /// Empty when nothing at all was recorded in the range, so a type the user didn't allow (which reads as no data)
    /// sends nothing instead of a row of zeros
    func hourlySums(id: String, from: Date, to: Date, calendar: Calendar) async throws -> [HourlyBucket] {
        guard to > from, let type = HealthTypes.sampleType(for: id) as? HKQuantityType,
              let unit = HealthTypes.unit(for: id) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate,
                                                    options: .cumulativeSum, anchorDate: calendar.startOfDay(for: from),
                                                    intervalComponents: DateComponents(hour: 1))
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var buckets: [HourlyBucket] = []
                var anyData = false
                collection?.enumerateStatistics(from: from, to: to) { statistics, _ in
                    let sum = statistics.sumQuantity()?.doubleValue(for: unit)
                    if sum != nil { anyData = true }
                    buckets.append(HourlyBucket(start: statistics.startDate, end: statistics.endDate, sum: sum ?? 0))
                }
                continuation.resume(returning: anyData ? buckets : [])
            }
            store.execute(query)
        }
    }

    static func isLockedError(_ error: Error) -> Bool {
        (error as? HKError)?.code == .errorDatabaseInaccessible
    }
}
