import XCTest
@testable import VitalCore

final class DailyTotalsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func hours(from start: Date, sums: [Double]) -> [HourlyBucket] {
        sums.enumerated().map { i, sum in
            let s = start.addingTimeInterval(Double(i) * 3600)
            return HourlyBucket(start: s, end: s.addingTimeInterval(3600), sum: sum)
        }
    }

    func testRunningTotalResetsAtMidnight() {
        // 22:00 to 02:00 across midnight
        let buckets = hours(from: date(20, 0), sums: Array(repeating: 0, count: 22) + [100, 50, 10, 20])
        let points = DailyTotals.points(buckets: buckets, after: date(20, 21), until: date(21, 2), calendar: calendar)
        XCTAssertEqual(points.map(\.value), [0, 100, 150, 10, 30])
        XCTAssertEqual(points.map(\.time), [date(20, 22), date(20, 23), date(21, 0), date(21, 1), date(21, 2)])
        XCTAssertEqual(points[2].startTime, date(20, 0))
        XCTAssertEqual(points[3].startTime, date(21, 0))
    }

    func testOnlyHoursAfterTheLastSentPointAndUpToTheLimit() {
        let buckets = hours(from: date(21, 0), sums: [1, 2, 3, 4, 5])
        let points = DailyTotals.points(buckets: buckets, after: date(21, 2), until: date(21, 4), calendar: calendar)
        XCTAssertEqual(points.map(\.value), [6, 10])
        XCTAssertEqual(points.map(\.time), [date(21, 3), date(21, 4)])
    }

    func testSendableEndWaitsForTheWatchToSync() {
        XCTAssertEqual(DailyTotals.sendableEnd(now: date(21, 10, 20), calendar: calendar), date(21, 9))
        XCTAssertEqual(DailyTotals.sendableEnd(now: date(21, 10, 40), calendar: calendar), date(21, 10))
    }

    func testQueryStartIsLocalMidnight() {
        XCTAssertEqual(DailyTotals.queryStart(after: date(21, 15, 30), calendar: calendar), date(21, 0))
    }
}
