import XCTest
@testable import VitalCore

/// The expected bytes come from the official opentelemetry-proto (Python 1.46.2, tools/golden_bytes.py)
final class OTLPEncoderTests: XCTestCase {
    func testEncodesLikeOfficialProto() {
        let request = ExportRequest(
            resourceAttributes: [
                Attribute("service.name", "apple-health"),
                Attribute("user", "alice"),
                Attribute("replica", .int(3)),
                Attribute("debug", .bool(false)),
                Attribute("ratio", .double(0.5)),
            ],
            scopeName: "tech.web-apps.vitalwire",
            scopeVersion: "1.0 (1)",
            metrics: [
                Metric(name: "health.heart_rate", description: "Heart rate", unit: "{beat}/min", kind: .gauge, points: [
                    DataPoint(attributes: [Attribute("health.source", "Apple Watch")],
                              time: Date(timeIntervalSince1970: 1_766_300_000), value: 62),
                    DataPoint(time: Date(timeIntervalSince1970: 1_766_300_060.5), value: 0),
                ]),
                Metric(name: "health.steps", description: "", unit: "{step}", kind: .cumulativeSum(monotonic: true), points: [
                    DataPoint(startTime: Date(timeIntervalSince1970: 1_766_242_800),
                              time: Date(timeIntervalSince1970: 1_766_300_000), value: 1234),
                ]),
            ])
        XCTAssertEqual(hex(OTLPEncoder.encode(request)), "0abc020a610a1e0a0c736572766963652e6e616d65120e0a0c6170706c652d6865616c74680a0f0a047573657212070a05616c6963650a0d0a077265706c696361120218030a0b0a056465627567120210000a120a05726174696f120921000000000000e03f12d6010a220a17746563682e7765622d617070732e766974616c776972651207312e302028312912750a116865616c74682e68656172745f72617465120a486561727420726174651a0a7b626561747d2f6d696e2a480a321900c0c5e27d288318210000000000004f403a1e0a0d6865616c74682e736f75726365120d0a0b4170706c652057617463680a1219007ddaf88b28831821000000000000000012390a0c6865616c74682e73746570731a067b737465707d3a210a1b11006017f977f482181900c0c5e27d28831821000000000048934010021801")
    }

    func testRequestWithoutMetricsStillHasResourceAndScope() {
        let request = ExportRequest(resourceAttributes: [Attribute("service.name", "apple-health")],
                                    scopeName: "s", scopeVersion: "", metrics: [])
        XCTAssertEqual(hex(OTLPEncoder.encode(request)), "0a290a200a1e0a0c736572766963652e6e616d65120e0a0c6170706c652d6865616c746812050a030a0173")
    }

    func testUnixNanos() {
        XCTAssertEqual(OTLPEncoder.unixNanos(Date(timeIntervalSince1970: 1_766_300_000)), 1_766_300_000_000_000_000)
        XCTAssertEqual(OTLPEncoder.unixNanos(Date(timeIntervalSince1970: 1_766_300_060.5)), 1_766_300_060_500_000_000)
        XCTAssertEqual(OTLPEncoder.unixNanos(Date(timeIntervalSince1970: 0)), 0)
    }

    func testVarint() {
        var w = ProtobufWriter()
        w.varint(300)
        XCTAssertEqual(w.bytes, [0xAC, 0x02])
    }

    private func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
