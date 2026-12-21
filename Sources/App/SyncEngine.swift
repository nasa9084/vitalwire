import Foundation
import HealthKit
import UIKit
import VitalCore

/// Reads what hasn't been sent yet and sends it. One run at a time: a request that comes in while a run
/// is going waits for one more run after it, so a burst of Health updates becomes two runs at most
actor SyncEngine {
    static let shared = SyncEngine()

    enum Trigger: String {
        case appOpened
        case manual
        case healthUpdate
        case backgroundRefresh

        var isBackground: Bool { self == .healthUpdate || self == .backgroundRefresh }
    }

    struct Summary: Sendable {
        var sentPoints = 0
        var stoppedBecause: String?
    }

    private let reader = HealthReader.shared
    private var running = false
    private var runAgain = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var lastSummary = Summary()

    @discardableResult
    func sync(trigger: Trigger) async -> Summary {
        if running {
            runAgain = true
            await withCheckedContinuation { waiters.append($0) }
            return lastSummary
        }
        running = true
        repeat {
            runAgain = false
            lastSummary = await runOnce(trigger: trigger)
        } while runAgain
        running = false
        let finished = waiters
        waiters = []
        finished.forEach { $0.resume() }
        await MainActor.run { NotificationCenter.default.post(name: .syncStateChanged, object: nil) }
        return lastSummary
    }

    // MARK: - One run

    private func runOnce(trigger: Trigger) async -> Summary {
        let settings = AppSettings.load()
        var state = SyncState.load()
        var summary = Summary()
        defer { state.save() }

        guard settings.destination.isConfigured else { return summary }
        if trigger.isBackground && !Entitlement.sendsAutomatically(settings) { return summary }

        // Health data can't be read about 10 minutes after the phone locks. Try again after it's unlocked
        let readable = await MainActor.run { UIApplication.shared.isProtectedDataAvailable }
        guard readable else {
            summary.stoppedBecause = String(localized: "The iPhone is locked. Health data is sent after it's unlocked.")
            state.lastProblem = summary.stoppedBecause
            return summary
        }

        let url: URL
        do {
            url = try settings.destination.validatedURL()
        } catch {
            summary.stoppedBecause = AppText.describe(error)
            state.lastProblem = summary.stoppedBecause
            return summary
        }
        let sender = Sender(url: url, headers: settings.destination.headers(secrets: SecretStore.load()), settings: settings)

        state.lastAttempt = Date()
        // In the background the system gives only a short time, so send a few batches and leave the rest for later
        var requestsLeft = trigger.isBackground ? 12 : 400
        let since = Date().addingTimeInterval(-Double(Entitlement.effectiveHistoryDays(settings)) * 86_400)
        let calendar = Calendar.current

        typesLoop: for metric in HealthCatalog.all where settings.enabledMetrics.contains(metric.id) {
            do {
                switch metric.kind {
                case .measurement, .sleep:
                    while requestsLeft > 0 {
                        let limit = state.batchLimit
                        let (samples, anchor) = try await reader.samples(id: metric.id, after: state.anchor(for: metric.id), since: since, limit: limit)
                        if samples.isEmpty {
                            state.setAnchor(anchor, for: metric.id)
                            break
                        }
                        let points = PointBuilder.points(for: metric, samples: samples, includeSource: settings.includeSource)
                        requestsLeft -= 1
                        let outcome = await sender.send(metric: metric, points: points)
                        if !apply(outcome, metric: metric, count: points.count, state: &state, summary: &summary) { break typesLoop }
                        if outcome == .shrinkBatch { break }
                        state.setAnchor(anchor, for: metric.id)
                        if samples.count < limit { break }
                    }
                case .dailyTotal:
                    let until = DailyTotals.sendableEnd(now: Date(), calendar: calendar)
                    let after = max(state.sentThrough[metric.id] ?? since, since)
                    guard until > after else { continue }
                    let buckets = try await reader.hourlySums(id: metric.id, from: DailyTotals.queryStart(after: after, calendar: calendar),
                                                              to: until, calendar: calendar)
                    let points = DailyTotals.points(buckets: buckets, after: after, until: until, calendar: calendar)
                    for chunk in Batching.chunks(points, limit: state.batchLimit) {
                        guard requestsLeft > 0 else { break }
                        requestsLeft -= 1
                        let outcome = await sender.send(metric: metric, points: chunk)
                        if !apply(outcome, metric: metric, count: chunk.count, state: &state, summary: &summary) { break typesLoop }
                        if outcome == .shrinkBatch { break }
                        state.sentThrough[metric.id] = chunk.last?.time
                    }
                    if points.isEmpty { state.sentThrough[metric.id] = until }
                }
            } catch {
                if HealthReader.isLockedError(error) {
                    summary.stoppedBecause = String(localized: "The iPhone is locked. Health data is sent after it's unlocked.")
                    break typesLoop
                }
                let message = String(localized: "Couldn't read \(String(localized: String.LocalizationValue(metric.title))) from Health: \(error.localizedDescription)")
                state.record(message, problem: true)
            }
        }

        state.lastProblem = summary.stoppedBecause
        if summary.sentPoints > 0 {
            state.record(String(localized: "Data points sent: \(summary.sentPoints)."))
        }
        return summary
    }

    /// Updates the state for one batch's outcome. Returns false when the run should stop
    private func apply(_ outcome: SendOutcome, metric: HealthMetric, count: Int, state: inout SyncState, summary: inout Summary) -> Bool {
        switch outcome {
        case .sent:
            summary.sentPoints += count
            state.lastSuccess = Date()
            return true
        case .rejected:
            state.record(String(localized: "The server refused \(count) data points of \(metric.metricName). They were skipped."), problem: true)
            return true
        case .shrinkBatch:
            state.batchLimit = SendPolicy.smallerBatch(than: state.batchLimit)
            state.record(String(localized: "The server said the request was too large. Sending smaller batches from now on."), problem: true)
            return true
        case .retryLater:
            summary.stoppedBecause = String(localized: "Couldn't reach the server. Trying again later.")
            return false
        case .checkSettings:
            summary.stoppedBecause = String(localized: "The server refused the request. Check the address and the credentials.")
            return false
        }
    }

    // MARK: - Preview and test

    struct PreviewItem: Identifiable, Sendable {
        var id: String { metric.id }
        var metric: HealthMetric
        var points: [DataPoint]
    }

    /// What the next run would send, without sending it or changing the state. The first batch of each type
    func preview() async throws -> [PreviewItem] {
        let settings = AppSettings.load()
        let state = SyncState.load()
        let since = Date().addingTimeInterval(-Double(Entitlement.effectiveHistoryDays(settings)) * 86_400)
        let calendar = Calendar.current
        var items: [PreviewItem] = []
        for metric in HealthCatalog.all where settings.enabledMetrics.contains(metric.id) {
            switch metric.kind {
            case .measurement, .sleep:
                let (samples, _) = try await reader.samples(id: metric.id, after: state.anchor(for: metric.id), since: since, limit: state.batchLimit)
                items.append(PreviewItem(metric: metric, points: PointBuilder.points(for: metric, samples: samples, includeSource: settings.includeSource)))
            case .dailyTotal:
                let until = DailyTotals.sendableEnd(now: Date(), calendar: calendar)
                let after = max(state.sentThrough[metric.id] ?? since, since)
                guard until > after else {
                    items.append(PreviewItem(metric: metric, points: []))
                    continue
                }
                let buckets = try await reader.hourlySums(id: metric.id, from: DailyTotals.queryStart(after: after, calendar: calendar),
                                                          to: until, calendar: calendar)
                items.append(PreviewItem(metric: metric, points: DailyTotals.points(buckets: buckets, after: after, until: until, calendar: calendar)))
            }
        }
        return items
    }

    /// Sends a request with no data points, to check the address and the credentials
    func testConnection(settings: AppSettings, secrets: DestinationSecrets) async -> Result<Int, Error> {
        do {
            let url = try settings.destination.validatedURL()
            let sender = Sender(url: url, headers: settings.destination.headers(secrets: secrets), settings: settings)
            return .success(try await sender.post(sender.request(metrics: [])))
        } catch {
            return .failure(error)
        }
    }
}

/// Builds and posts OTLP requests
struct Sender {
    let url: URL
    let headers: [String: String]
    let settings: AppSettings

    func request(metrics: [Metric]) -> ExportRequest {
        var attributes = [Attribute("service.name", settings.serviceName.isEmpty ? "apple-health" : settings.serviceName)]
        for item in settings.resourceAttributes where !item.key.trimmingCharacters(in: .whitespaces).isEmpty {
            attributes.append(Attribute(item.key.trimmingCharacters(in: .whitespaces), item.value))
        }
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        return ExportRequest(resourceAttributes: attributes, scopeName: Bundle.main.bundleIdentifier ?? "tech.web-apps.vitalwire",
                             scopeVersion: version, metrics: metrics)
    }

    func send(metric: HealthMetric, points: [DataPoint]) async -> SendOutcome {
        do {
            let status = try await post(request(metrics: [PointBuilder.otlpMetric(metric, points: points)]))
            return SendPolicy.outcome(httpStatus: status)
        } catch {
            return .retryLater
        }
    }

    func post(_ export: ExportRequest) async throws -> Int {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue(OTLPEncoder.contentType, forHTTPHeaderField: "Content-Type")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.httpBody = OTLPEncoder.encode(export)
        let (_, response) = try await URLSession.shared.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }
}

extension Notification.Name {
    static let syncStateChanged = Notification.Name("tech.web-apps.vitalwire.syncStateChanged")
}
