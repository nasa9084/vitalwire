import Foundation

/// The value of an OTLP attribute
public enum AttributeValue: Equatable, Hashable, Sendable {
    case string(String)
    case bool(Bool)
    case int(Int64)
    case double(Double)
}

/// An OTLP attribute (KeyValue)
public struct Attribute: Equatable, Hashable, Sendable {
    public var key: String
    public var value: AttributeValue

    public init(_ key: String, _ value: AttributeValue) {
        self.key = key
        self.value = value
    }

    public init(_ key: String, _ value: String) {
        self.init(key, .string(value))
    }
}

/// One point of a metric (NumberDataPoint with a double value)
public struct DataPoint: Equatable, Sendable {
    public var attributes: [Attribute]
    /// Start of the period a cumulative sum counts from. nil for gauges
    public var startTime: Date?
    public var time: Date
    public var value: Double

    public init(attributes: [Attribute] = [], startTime: Date? = nil, time: Date, value: Double) {
        self.attributes = attributes
        self.startTime = startTime
        self.time = time
        self.value = value
    }
}

public enum MetricKind: Equatable, Sendable {
    case gauge
    /// A Sum with cumulative temporality
    case cumulativeSum(monotonic: Bool)
}

public struct Metric: Equatable, Sendable {
    public var name: String
    public var description: String
    public var unit: String
    public var kind: MetricKind
    public var points: [DataPoint]

    public init(name: String, description: String, unit: String, kind: MetricKind, points: [DataPoint]) {
        self.name = name
        self.description = description
        self.unit = unit
        self.kind = kind
        self.points = points
    }
}

/// An ExportMetricsServiceRequest with one resource and one instrumentation scope
public struct ExportRequest: Equatable, Sendable {
    public var resourceAttributes: [Attribute]
    public var scopeName: String
    public var scopeVersion: String
    public var metrics: [Metric]

    public init(resourceAttributes: [Attribute], scopeName: String, scopeVersion: String, metrics: [Metric]) {
        self.resourceAttributes = resourceAttributes
        self.scopeName = scopeName
        self.scopeVersion = scopeVersion
        self.metrics = metrics
    }

    public var pointCount: Int { metrics.reduce(0) { $0 + $1.points.count } }
}

/// OTLP/HTTP protobuf encoding (opentelemetry-proto, collector/metrics/v1)
public enum OTLPEncoder {
    public static let contentType = "application/x-protobuf"

    /// Aggregation temporality enum value for CUMULATIVE
    static let cumulative: Int64 = 2

    public static func encode(_ request: ExportRequest) -> Data {
        var w = ProtobufWriter()
        // ExportMetricsServiceRequest.resource_metrics = 1
        w.message(1) { rm in
            // ResourceMetrics.resource = 1
            rm.message(1) { resource in
                // Resource.attributes = 1
                for attribute in request.resourceAttributes {
                    resource.message(1) { writeKeyValue(attribute, into: &$0) }
                }
            }
            // ResourceMetrics.scope_metrics = 2
            rm.message(2) { sm in
                // ScopeMetrics.scope = 1
                sm.message(1) { scope in
                    scope.string(1, request.scopeName)
                    scope.string(2, request.scopeVersion)
                }
                // ScopeMetrics.metrics = 2
                for metric in request.metrics {
                    sm.message(2) { writeMetric(metric, into: &$0) }
                }
            }
        }
        return Data(w.bytes)
    }

    static func writeMetric(_ metric: Metric, into w: inout ProtobufWriter) {
        w.string(1, metric.name)
        w.string(2, metric.description)
        w.string(3, metric.unit)
        switch metric.kind {
        case .gauge:
            // Metric.gauge = 5, Gauge.data_points = 1
            w.message(5) { gauge in
                for point in metric.points {
                    gauge.message(1) { writePoint(point, into: &$0) }
                }
            }
        case .cumulativeSum(let monotonic):
            // Metric.sum = 7: data_points = 1, aggregation_temporality = 2, is_monotonic = 3
            w.message(7) { sum in
                for point in metric.points {
                    sum.message(1) { writePoint(point, into: &$0) }
                }
                sum.int64(2, cumulative)
                sum.bool(3, monotonic)
            }
        }
    }

    static func writePoint(_ point: DataPoint, into w: inout ProtobufWriter) {
        // NumberDataPoint: start_time_unix_nano = 2, time_unix_nano = 3, as_double = 4 (oneof), attributes = 7
        if let start = point.startTime {
            w.fixed64(2, unixNanos(start))
        }
        w.fixed64(3, unixNanos(point.time))
        w.double(4, point.value, always: true)
        for attribute in point.attributes {
            w.message(7) { writeKeyValue(attribute, into: &$0) }
        }
    }

    static func writeKeyValue(_ attribute: Attribute, into w: inout ProtobufWriter) {
        // KeyValue: key = 1, value = 2 (AnyValue: string 1, bool 2, int 3, double 4, all in one oneof)
        w.string(1, attribute.key)
        w.message(2) { anyValue in
            switch attribute.value {
            case .string(let s): anyValue.string(1, s, always: true)
            case .bool(let b): anyValue.bool(2, b, always: true)
            case .int(let i): anyValue.int64(3, i, always: true)
            case .double(let d): anyValue.double(4, d, always: true)
            }
        }
    }

    /// Nanoseconds since the Unix epoch. Whole seconds and the fraction are converted apart,
    /// so whole-second times come out exact
    public static func unixNanos(_ date: Date) -> UInt64 {
        let t = date.timeIntervalSince1970
        guard t > 0 else { return 0 }
        let seconds = t.rounded(.down)
        let fraction = ((t - seconds) * 1_000_000_000).rounded()
        return UInt64(seconds) * 1_000_000_000 + UInt64(fraction)
    }
}
