import XCTest
@testable import MacWallpaper

final class ModelAndStorageTests: XCTestCase {
    func testSettingsDecodeToleratesMissingAndUnknownKeys() throws {
        let json = #"{"loopPlayback": false, "someFutureKey": 42}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertFalse(s.loopPlayback)
        XCTAssertEqual(s.performanceMode, .automatic)
        XCTAssertFalse(s.ambient.isEnabled, "ambient sound must be off by default")
    }

    func testSettingsRoundTrip() throws {
        var s = AppSettings(); s.defaultBlur = 0.4; s.performanceMode = .batterySaver
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func testLibraryDataFromSchemaOneMigrates() throws {
        let json = #"{"items": []}"#.data(using: .utf8)!
        var lib = try JSONDecoder().decode(LibraryData.self, from: json)
        var state = StateData()
        XCTAssertEqual(lib.schemaVersion, 1)
        _ = Migrator.migrate(library: &lib, state: &state)
        XCTAssertEqual(lib.schemaVersion, Schema.current)
    }

    func testMigratorFlagsBackfillAndKeepsItems() {
        var lib = LibraryData()
        lib.schemaVersion = 1
        lib.items = [WallpaperItem(name: "A", kind: .image, storedFileName: "a.jpg", originalFileName: "a.jpg")]
        var st = StateData()
        let o = Migrator.migrate(library: &lib, state: &st)
        XCTAssertTrue(o.needsHashBackfill)
        XCTAssertEqual(lib.items.count, 1)
    }

    func testFutureSchemaDetected() {
        XCTAssertTrue(Migrator.isFromFuture(Schema.current + 1))
        XCTAssertFalse(Migrator.isFromFuture(Schema.current))
    }

    func testEffectSettingsDefaultsAndDecode() throws {
        let e = try JSONDecoder().decode(EffectSettings.self, from: "{}".data(using: .utf8)!)
        XCTAssertEqual(e.playbackSpeed, 1); XCTAssertEqual(e.blur, 0); XCTAssertEqual(e.scaling, .fill)
    }

    func testColorSwatchHexRoundTrip() {
        let c = ColorSwatch(hex: "#FF8000")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.hex.uppercased(), "#FF8000")
        XCTAssertNil(ColorSwatch(hex: "nope"))
    }

    func testCropRectAspectAndBounds() {
        let r = ImageEditorEngine.cropRect(aspect: 16.0 / 9, imageAspect: 1, zoom: 1, centerX: 0.5, centerY: 0.5)
        XCTAssertEqual(r.width, 1, accuracy: 0.001)
        XCTAssertEqual(r.height, 9.0 / 16, accuracy: 0.001)
        let z = ImageEditorEngine.cropRect(aspect: 1, imageAspect: 1, zoom: 2, centerX: 0, centerY: 1)
        XCTAssertGreaterThanOrEqual(z.minX, 0); XCTAssertLessThanOrEqual(z.maxY, 1.0001)
    }

    func testPerceptualHashDistance() {
        XCTAssertEqual(PerceptualHasher.hammingDistance(0, 0), 0)
        XCTAssertEqual(PerceptualHasher.hammingDistance(0, UInt64.max), 64)
        XCTAssertEqual(PerceptualHasher.hammingDistance(0b1011, 0b0001), 2)
    }

    func testContentHashIsStableAndDistinct() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.bin"), b = dir.appendingPathComponent("b.bin")
        try Data([1, 2, 3]).write(to: a); try Data([1, 2, 4]).write(to: b)
        XCTAssertEqual(try ContentHasher.sha256(of: a), try ContentHasher.sha256(of: a))
        XCTAssertNotEqual(try ContentHasher.sha256(of: a), try ContentHasher.sha256(of: b))
    }

    func testPerformanceResolverAutomatic() {
        let s = AppSettings()
        let plugged = PerformanceProfileResolver.resolve(mode: .automatic, onBattery: false, batteryPercent: nil, lowPower: false, thermal: .nominal, settings: s)
        XCTAssertNil(plugged.maxFrameRate)
        let low = PerformanceProfileResolver.resolve(mode: .automatic, onBattery: true, batteryPercent: 10, lowPower: false, thermal: .nominal, settings: s)
        XCTAssertNotNil(low.maxFrameRate)
        let hot = PerformanceProfileResolver.resolve(mode: .automatic, onBattery: false, batteryPercent: nil, lowPower: false, thermal: .critical, settings: s)
        XCTAssertNotNil(hot.maxFrameRate)
    }

    func testPlaylistRuntimeCodable() throws {
        var rt = PlaylistRuntime(); rt.currentIndex = 3; rt.nextFire = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(try JSONDecoder().decode(PlaylistRuntime.self, from: JSONEncoder().encode(rt)), rt)
    }
}
