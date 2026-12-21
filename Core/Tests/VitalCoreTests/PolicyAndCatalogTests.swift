import XCTest
@testable import VitalCore

final class PolicyAndCatalogTests: XCTestCase {
    func testOutcomes() {
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 200), .sent)
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 204), .sent)
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 401), .checkSettings)
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 404), .checkSettings)
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 413), .shrinkBatch)
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 429), .retryLater)
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 400), .rejected)
        XCTAssertEqual(SendPolicy.outcome(httpStatus: 503), .retryLater)
        XCTAssertEqual(SendPolicy.smallerBatch(than: 2000), 1000)
        XCTAssertEqual(SendPolicy.smallerBatch(than: 150), SendPolicy.minimumBatchLimit)
    }

    func testCatalogIDsAndNamesAreUnique() {
        let ids = HealthCatalog.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        let names = HealthCatalog.all.map(\.metricName)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertTrue(HealthCatalog.defaultEnabled.isSubset(of: Set(ids)))
        XCTAssertTrue(names.allSatisfy { $0.hasPrefix("health.") })
    }

    func testSleepPoints() {
        let sleep = HealthCatalog.metric(id: "sleep")!
        let start = Date(timeIntervalSince1970: 1_766_250_000)
        let sample = HealthSample(start: start, end: start.addingTimeInterval(1800), value: 0, sourceName: "Apple Watch", sleepStage: 4)
        let points = PointBuilder.points(for: sleep, samples: [sample], includeSource: true)
        XCTAssertEqual(points.first?.value, 1800)
        XCTAssertEqual(points.first?.time, sample.end)
        XCTAssertEqual(points.first?.attributes, [Attribute("health.sleep.stage", "deep"), Attribute("health.source", "Apple Watch")])
    }

    func testMeasurementPointsWithoutSource() {
        let hr = HealthCatalog.metric(id: "heart_rate")!
        let t = Date(timeIntervalSince1970: 1_766_250_000)
        let points = PointBuilder.points(for: hr, samples: [HealthSample(start: t, end: t, value: 61, sourceName: "Watch")], includeSource: false)
        XCTAssertEqual(points, [DataPoint(time: t, value: 61)])
    }

    func testChunks() {
        XCTAssertEqual(Batching.chunks([1, 2, 3, 4, 5], limit: 2), [[1, 2], [3, 4], [5]])
        XCTAssertEqual(Batching.chunks([Int](), limit: 2), [])
    }

    func testDestinationURL() throws {
        var d = Destination()
        d.url = "https://otel.example.com/v1/metrics"
        XCTAssertEqual(try d.validatedURL().host, "otel.example.com")
        d.url = "http://192.168.1.10:4318/v1/metrics"
        XCTAssertNoThrow(try d.validatedURL())
        d.url = "http://homelab.local:9090/api/v1/otlp/v1/metrics"
        XCTAssertNoThrow(try d.validatedURL())
        d.url = "http://example.com/v1/metrics"
        XCTAssertThrowsError(try d.validatedURL()) { XCTAssertEqual($0 as? DestinationError, .insecure) }
        d.url = "  "
        XCTAssertThrowsError(try d.validatedURL()) { XCTAssertEqual($0 as? DestinationError, .empty) }
    }

    func testLocalHosts() {
        XCTAssertTrue(Destination.isLocalHost("10.0.0.5"))
        XCTAssertTrue(Destination.isLocalHost("172.20.1.1"))
        XCTAssertFalse(Destination.isLocalHost("172.32.1.1"))
        XCTAssertTrue(Destination.isLocalHost("nas"))
        XCTAssertFalse(Destination.isLocalHost("8.8.8.8"))
    }

    func testHeaders() {
        var d = Destination()
        d.auth = .basic
        d.username = "123456"
        d.headerNames = ["X-Scope-OrgID"]
        var s = DestinationSecrets()
        s.password = "glc_token\n"
        s.headerValues = ["X-Scope-OrgID": "home"]
        let headers = d.headers(secrets: s)
        XCTAssertEqual(headers["Authorization"], "Basic " + Data("123456:glc_token".utf8).base64EncodedString())
        XCTAssertEqual(headers["X-Scope-OrgID"], "home")
    }
}
