import XCTest
@testable import MacWallpaper

final class SchedulingLogicTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func date(_ h: Int, _ m: Int = 0, day: Int = 10) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 6, day: day, hour: h, minute: m))!
    }

    func testDynamicTimelineSelectsLatestPastEntry() {
        let a = DynamicEntry(itemID: UUID(), label: "Morning", trigger: .clock(minute: 6 * 60))
        let b = DynamicEntry(itemID: UUID(), label: "Evening", trigger: .clock(minute: 18 * 60))
        let sun = { (_: Date) in DynamicTimeline.Sun(sunrise: nil, sunset: nil) }
        XCTAssertEqual(DynamicTimeline.current(entries: [a, b], at: date(12), calendar: cal, sunProvider: sun)?.id, a.id)
        XCTAssertEqual(DynamicTimeline.current(entries: [a, b], at: date(20), calendar: cal, sunProvider: sun)?.id, b.id)
    }

    func testDynamicTimelineBeforeFirstEntryUsesPreviousDaysLast() {
        let a = DynamicEntry(itemID: UUID(), label: "Morning", trigger: .clock(minute: 6 * 60))
        let b = DynamicEntry(itemID: UUID(), label: "Evening", trigger: .clock(minute: 18 * 60))
        let sun = { (_: Date) in DynamicTimeline.Sun(sunrise: nil, sunset: nil) }
        XCTAssertEqual(DynamicTimeline.current(entries: [a, b], at: date(3), calendar: cal, sunProvider: sun)?.id, b.id)
    }

    func testSunOffsetsAreApplied() {
        let e = DynamicEntry(itemID: UUID(), label: "Dusk", trigger: .sunset(offsetMinutes: -30))
        let sun = DynamicTimeline.Sun(sunrise: date(6), sunset: date(19))
        let fires = DynamicTimeline.fireDates(entries: [e], on: date(0), calendar: cal, sun: sun)
        XCTAssertEqual(fires.first?.fireDate, date(18, 30))
    }

    func testNextFireWrapsToTomorrow() {
        let a = DynamicEntry(itemID: UUID(), label: "Morning", trigger: .clock(minute: 6 * 60))
        let sun = { (_: Date) in DynamicTimeline.Sun(sunrise: nil, sunset: nil) }
        let next = DynamicTimeline.nextFire(entries: [a], after: date(12), calendar: cal, sunProvider: sun)
        XCTAssertEqual(next, date(6, day: 11))
    }

    func testEmptyTimeline() {
        let sun = { (_: Date) in DynamicTimeline.Sun(sunrise: nil, sunset: nil) }
        XCTAssertNil(DynamicTimeline.current(entries: [], at: Date(), calendar: cal, sunProvider: sun))
        XCTAssertNil(DynamicTimeline.nextFire(entries: [], after: Date(), calendar: cal, sunProvider: sun))
    }

    func testSolarCalculatorEquatorOrder() {
        let t = SolarCalculator.sunTimes(on: date(12), latitude: 0, longitude: 0, timeZone: TimeZone(identifier: "UTC")!)
        guard let r = t.sunrise, let s = t.sunset else { return XCTFail("expected sunrise and sunset at the equator") }
        XCTAssertLessThan(r, s)
        XCTAssertEqual(s.timeIntervalSince(r), 12 * 3600, accuracy: 1800)
    }

    func testSolarCalculatorPolarNight() {
        let dec = cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
        let t = SolarCalculator.sunTimes(on: dec, latitude: 80, longitude: 0, timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertNil(t.sunrise); XCTAssertNil(t.sunset)
    }

    // MARK: Playlists

    func testRepeatPlaylistWraps() {
        let r = PlaylistSequencer.nextIndex(current: 2, count: 3, step: 1, repeatMode: .playlist)
        XCTAssertEqual(r?.index, 0); XCTAssertEqual(r?.wrapped, true)
    }

    func testPlayOnceEnds() {
        XCTAssertNil(PlaylistSequencer.nextIndex(current: 2, count: 3, step: 1, repeatMode: .off))
    }

    func testSingleItemRepeatStays() {
        XCTAssertEqual(PlaylistSequencer.nextIndex(current: 1, count: 3, step: 1, repeatMode: .singleItem)?.index, 1)
    }

    func testPreviousFromStartWraps() {
        XCTAssertEqual(PlaylistSequencer.nextIndex(current: 0, count: 3, step: -1, repeatMode: .playlist)?.index, 2)
    }

    func testShuffleKeepsAllElementsAndAvoidsRepeat() {
        let ids = (0..<6).map { _ in UUID() }
        for _ in 0..<50 {
            let s = PlaylistSequencer.shuffled(ids, avoidFirst: ids[0])
            XCTAssertEqual(Set(s), Set(ids)); XCTAssertEqual(s.count, ids.count)
            XCTAssertNotEqual(s.first, ids[0])
        }
    }

    func testRuleMatchingWeekdayAndWindow() {
        // 2026-06-10 is a Wednesday (weekday 4).
        var rule = PlaylistScheduleRule(playlistID: UUID())
        rule.weekdays = [4]; rule.startMinute = 9 * 60; rule.endMinute = 17 * 60
        XCTAssertTrue(PlaylistRuleMatcher.matches(rule, at: date(10), calendar: cal))
        XCTAssertFalse(PlaylistRuleMatcher.matches(rule, at: date(18), calendar: cal))
        XCTAssertFalse(PlaylistRuleMatcher.matches(rule, at: date(10, day: 11), calendar: cal))
        rule.isEnabled = false
        XCTAssertFalse(PlaylistRuleMatcher.matches(rule, at: date(10), calendar: cal))
    }

    func testOvernightRule() {
        var rule = PlaylistScheduleRule(playlistID: UUID())
        rule.startMinute = 22 * 60; rule.endMinute = 6 * 60
        XCTAssertTrue(PlaylistRuleMatcher.matches(rule, at: date(23), calendar: cal))
        XCTAssertTrue(PlaylistRuleMatcher.matches(rule, at: date(2), calendar: cal))
        XCTAssertFalse(PlaylistRuleMatcher.matches(rule, at: date(12), calendar: cal))
    }
}
