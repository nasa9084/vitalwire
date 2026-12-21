import Foundation
import HealthKit
import Security
import VitalCore

/// What the user set. Kept in UserDefaults; secrets are in the Keychain (SecretStore)
struct AppSettings: Codable, Equatable {
    var destination = Destination()
    var enabledMetrics: Set<String> = HealthCatalog.defaultEnabled
    var serviceName = "apple-health"
    /// Extra resource attributes, such as user=alice when a household shares one server
    var resourceAttributes: [ResourceAttribute] = []
    /// Add the sample's source (such as "Apple Watch") as the health.source attribute
    var includeSource = true
    /// Send automatically in the background. Needs the purchase
    var automaticSending = true
    /// How many past days to send. Over 1 needs the purchase
    var historyDays = 1
    var onboarded = false

    struct ResourceAttribute: Codable, Equatable, Identifiable, Hashable {
        var id = UUID()
        var key = ""
        var value = ""
    }

    private static let key = "settings"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// Whether "Automatic Sending" was bought. PurchaseStore keeps it current from StoreKit;
/// the copy here lets background runs check it without waiting for StoreKit
enum Entitlement {
    private static let key = "unlocked"
    static var isUnlocked: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static let freeHistoryDays = 1
    static let historyChoices = [1, 7, 30, 90]

    static func effectiveHistoryDays(_ settings: AppSettings) -> Int {
        isUnlocked ? max(1, settings.historyDays) : freeHistoryDays
    }

    static func sendsAutomatically(_ settings: AppSettings) -> Bool {
        isUnlocked && settings.automaticSending
    }
}

/// How far each data type has been sent, and what happened lately. Kept as a file in Application Support.
/// Holds no Health values: only HealthKit anchors, times, counts and messages
struct SyncState: Codable {
    /// Archived HKQueryAnchor per measurement or sleep type
    var anchors: [String: Data] = [:]
    /// End of the last hour sent, per daily-total type
    var sentThrough: [String: Date] = [:]
    var batchLimit = SendPolicy.defaultBatchLimit
    var lastSuccess: Date?
    var lastAttempt: Date?
    var lastProblem: String?
    var log: [LogEntry] = []

    struct LogEntry: Codable, Identifiable {
        var id = UUID()
        var date: Date
        var message: String
        var isProblem: Bool
    }

    mutating func record(_ message: String, problem: Bool = false) {
        log.insert(LogEntry(date: Date(), message: message, isProblem: problem), at: 0)
        if log.count > 100 { log.removeLast(log.count - 100) }
    }

    func anchor(for id: String) -> HKQueryAnchor? {
        guard let data = anchors[id] else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    mutating func setAnchor(_ anchor: HKQueryAnchor?, for id: String) {
        guard let anchor, let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) else { return }
        anchors[id] = data
    }

    /// Start over for one type, such as after it was turned off and on again
    mutating func reset(_ id: String) {
        anchors[id] = nil
        sentThrough[id] = nil
    }

    private static var url: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("sync-state.json")
    }

    static func load() -> SyncState {
        guard let data = try? Data(contentsOf: url), let state = try? JSONDecoder().decode(SyncState.self, from: data) else {
            return SyncState()
        }
        return state
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        // Readable after the first unlock, so background runs can update it while the phone is locked
        try? data.write(to: Self.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// The destination's secrets in the Keychain: this device only, never synced or backed up
enum SecretStore {
    private static let service = "tech.web-apps.vitalwire.destination"
    private static let account = "secrets"

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func load() -> DestinationSecrets {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let secrets = try? JSONDecoder().decode(DestinationSecrets.self, from: data) else {
            return DestinationSecrets()
        }
        return secrets
    }

    static func save(_ secrets: DestinationSecrets) {
        guard let data = try? JSONEncoder().encode(secrets) else { return }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
    }
}
