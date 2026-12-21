import BackgroundTasks
import Foundation
import HealthKit
import VitalCore

/// Automatic sending: Health wakes the app when new data is saved (background delivery), and a background
/// refresh about once an hour catches what that misses. Both only when "Automatic Sending" is bought and on
enum BackgroundSync {
    static let refreshID = "tech.web-apps.vitalwire.refresh"
    private static var observers: [HKObserverQuery] = []

    /// Call before the app finishes launching
    static func register() {
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            handle(task)
        }
    }

    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        scheduleRefresh()
        let work = Task {
            await SyncEngine.shared.sync(trigger: .backgroundRefresh)
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }

    /// Starts or stops watching Health to match the settings and the purchase. Call at launch and when either changes
    @MainActor
    static func apply() {
        let settings = AppSettings.load()
        let store = HealthReader.shared.store
        observers.forEach { store.stop($0) }
        observers = []
        guard HealthReader.isAvailable, Entitlement.sendsAutomatically(settings), settings.destination.isConfigured else {
            store.disableAllBackgroundDelivery { _, _ in }
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshID)
            return
        }
        for metric in HealthCatalog.all where settings.enabledMetrics.contains(metric.id) {
            guard let type = HealthTypes.sampleType(for: metric.id) else { continue }
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else {
                    completion()
                    return
                }
                Task {
                    await SyncEngine.shared.sync(trigger: .healthUpdate)
                    completion()
                }
            }
            store.execute(query)
            observers.append(query)
            // The system lowers this to hourly for types like steps
            store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
        }
        scheduleRefresh()
    }
}
