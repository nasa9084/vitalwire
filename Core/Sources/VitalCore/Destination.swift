import Foundation

/// The kind of OTLP receiver. Only changes the hints and the address example; sending is the same
public enum DestinationKind: String, Codable, CaseIterable, Sendable {
    case collector
    case prometheus
    case grafanaCloud
    case other

    /// English name; the app localizes it
    public var title: String {
        switch self {
        case .collector: return "OpenTelemetry Collector"
        case .prometheus: return "Prometheus"
        case .grafanaCloud: return "Grafana Cloud"
        case .other: return "Other"
        }
    }

    public var exampleURL: String {
        switch self {
        case .collector: return "https://collector.example.com:4318/v1/metrics"
        case .prometheus: return "https://prometheus.example.com/api/v1/otlp/v1/metrics"
        case .grafanaCloud: return "https://otlp-gateway-prod-us-east-0.grafana.net/otlp/v1/metrics"
        case .other: return "https://example.com/v1/metrics"
        }
    }

    public var suggestedAuth: AuthMethod {
        switch self {
        case .grafanaCloud: return .basic
        default: return .none
        }
    }
}

public enum AuthMethod: String, Codable, CaseIterable, Sendable {
    case none
    case basic
    case bearer
}

/// Where to send. Secrets (password, token, header values) are kept apart, in the Keychain
public struct Destination: Codable, Equatable, Sendable {
    public var kind: DestinationKind = .collector
    /// The metrics endpoint itself, including /v1/metrics
    public var url: String = ""
    public var auth: AuthMethod = .none
    public var username: String = ""
    /// Names of extra headers; their values are secrets
    public var headerNames: [String] = []

    public init() {}

    public var isConfigured: Bool { !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

public struct DestinationSecrets: Codable, Equatable, Sendable {
    public var password: String = ""
    public var token: String = ""
    public var headerValues: [String: String] = [:]

    public init() {}
}

public enum DestinationError: LocalizedError, Equatable {
    case empty
    case invalid
    case insecure

    /// English; the app localizes it
    public var errorDescription: String? {
        switch self {
        case .empty: return "Enter the address of your OTLP endpoint."
        case .invalid: return "The address isn't a valid URL."
        case .insecure: return "Use https://. Plain http:// works only for servers on your local network."
        }
    }
}

extension Destination {
    public func validatedURL() throws -> URL {
        let text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw DestinationError.empty }
        guard let parsed = URL(string: text), let scheme = parsed.scheme?.lowercased(),
              let host = parsed.host, !host.isEmpty else { throw DestinationError.invalid }
        switch scheme {
        case "https": return parsed
        case "http":
            guard Self.isLocalHost(host) else { throw DestinationError.insecure }
            return parsed
        default:
            throw DestinationError.invalid
        }
    }

    /// Hosts that App Transport Security lets through over plain http with NSAllowsLocalNetworking:
    /// names without a dot, .local names, and private or link-local IP addresses
    public static func isLocalHost(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if h == "localhost" || h.hasSuffix(".local") { return true }
        if !h.contains(".") && !h.contains(":") { return true }
        if h == "::1" || h.hasPrefix("fe80:") || h.hasPrefix("fd") || h.hasPrefix("fc") { return h.contains(":") }
        let parts = h.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        default: return false
        }
    }

    /// HTTP headers for the request, apart from Content-Type
    public func headers(secrets: DestinationSecrets) -> [String: String] {
        var result: [String: String] = [:]
        switch auth {
        case .none:
            break
        case .basic:
            let pair = "\(username.trimmingCharacters(in: .whitespacesAndNewlines)):\(secrets.password.trimmingCharacters(in: .whitespacesAndNewlines))"
            result["Authorization"] = "Basic " + Data(pair.utf8).base64EncodedString()
        case .bearer:
            result["Authorization"] = "Bearer " + secrets.token.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for name in headerNames {
            let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, let value = secrets.headerValues[key] else { continue }
            result[key] = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }
}
