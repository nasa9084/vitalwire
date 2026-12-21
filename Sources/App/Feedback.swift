import Foundation
import UIKit

/// The feedback form shared by the developer's apps (Tally). Hidden fields tell which app,
/// version and device it came from, so the form skips asking which app
enum Feedback {
    static let formURL = "https://tally.so/r/4a2Arr"

    @MainActor
    static var url: URL {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        var components = URLComponents(string: formURL)!
        components.queryItems = [
            URLQueryItem(name: "app", value: "Vitalwire"),
            URLQueryItem(name: "app_version", value: "\(short) (\(build))"),
            URLQueryItem(name: "os_version", value: "iOS \(UIDevice.current.systemVersion)"),
            URLQueryItem(name: "device", value: modelIdentifier),
        ]
        return components.url ?? URL(string: formURL)!
    }

    /// Such as "iPhone17,2": tells the model apart where UIDevice only says "iPhone"
    private static var modelIdentifier: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
