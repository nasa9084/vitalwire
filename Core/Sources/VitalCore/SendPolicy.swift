import Foundation

/// What to do after sending a batch
public enum SendOutcome: Equatable, Sendable {
    /// Accepted: mark the batch as sent
    case sent
    /// Try the same batch again later (no connection, server busy or down). Stop this run
    case retryLater
    /// The server can't be used as set up (wrong address or credentials). Stop this run and tell the user
    case checkSettings
    /// Too large: send smaller batches from now on
    case shrinkBatch
    /// The server refused the data itself. Sending it again won't help, so mark it as sent and record it
    case rejected
}

public enum SendPolicy {
    public static let defaultBatchLimit = 2000
    public static let minimumBatchLimit = 100

    public static func outcome(httpStatus status: Int) -> SendOutcome {
        switch status {
        case 200..<300: return .sent
        case 401, 403, 404, 405: return .checkSettings
        case 408, 429: return .retryLater
        case 413: return .shrinkBatch
        case 400..<500: return .rejected
        default: return .retryLater
        }
    }

    public static func smallerBatch(than limit: Int) -> Int {
        max(minimumBatchLimit, limit / 2)
    }
}
