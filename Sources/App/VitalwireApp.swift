import SwiftUI
import UIKit
import VitalCore

@main
struct VitalwireApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @State private var purchases = PurchaseStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(model)
                .environment(purchases)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.reload()
                Task { await model.send(trigger: .appOpened) }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Both must be set up before launch finishes: Health delivers background updates to the
        // observer queries started here, and background tasks must be registered here
        BackgroundSync.register()
        BackgroundSync.apply()
        return true
    }
}

/// The app's state for the screens: settings, secrets and how sending went
@MainActor
@Observable
final class AppModel {
    // Written out by hand instead of didSet, which @Observable does not handle the same way in every Xcode
    @ObservationIgnored private var _settings = AppSettings.load()
    var settings: AppSettings {
        get {
            access(keyPath: \.settings)
            return _settings
        }
        set {
            withMutation(keyPath: \.settings) {
                let old = _settings
                _settings = newValue
                guard newValue != old else { return }
                newValue.save()
                // A longer history, or a type turned back on, is sent again from the start of the history,
                // because the saved anchors only find samples added after them
                var restart = newValue.enabledMetrics.subtracting(old.enabledMetrics)
                if Entitlement.effectiveHistoryDays(newValue) > Entitlement.effectiveHistoryDays(old) {
                    restart.formUnion(newValue.enabledMetrics)
                }
                if !restart.isEmpty {
                    var state = SyncState.load()
                    restart.forEach { state.reset($0) }
                    state.save()
                }
                if newValue.automaticSending != old.automaticSending
                    || newValue.enabledMetrics != old.enabledMetrics
                    || newValue.destination != old.destination {
                    BackgroundSync.apply()
                }
            }
        }
    }

    @ObservationIgnored private var _secrets = SecretStore.load()
    var secrets: DestinationSecrets {
        get {
            access(keyPath: \.secrets)
            return _secrets
        }
        set {
            withMutation(keyPath: \.secrets) {
                guard newValue != _secrets else { return }
                _secrets = newValue
                SecretStore.save(newValue)
            }
        }
    }

    private(set) var state = SyncState.load()
    private(set) var isSending = false
    /// The outcome of the last run started from the screen
    private(set) var message: String?

    init() {
        NotificationCenter.default.addObserver(forName: .syncStateChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state = SyncState.load() }
        }
    }

    func reload() {
        settings = AppSettings.load()
        state = SyncState.load()
    }

    func send(trigger: SyncEngine.Trigger) async {
        guard settings.onboarded, settings.destination.isConfigured else { return }
        isSending = true
        let summary = await SyncEngine.shared.sync(trigger: trigger)
        isSending = false
        state = SyncState.load()
        if let reason = summary.stoppedBecause {
            message = reason
        } else if trigger == .manual {
            message = summary.sentPoints == 0
                ? String(localized: "Nothing new to send.")
                : String(localized: "Data points sent: \(summary.sentPoints).")
        } else {
            message = nil
        }
    }

    func requestHealthAccess() async {
        try? await HealthReader.shared.requestAuthorization(ids: HealthCatalog.all.map(\.id))
    }

    /// Turning a type on asks for access to it (only types not asked about before show in the sheet)
    func setEnabled(_ id: String, _ on: Bool) {
        if on {
            settings.enabledMetrics.insert(id)
            Task { try? await HealthReader.shared.requestAuthorization(ids: [id]) }
        } else {
            settings.enabledMetrics.remove(id)
        }
    }
}
