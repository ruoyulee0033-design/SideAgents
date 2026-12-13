import Foundation
import XCTest

@testable import SideAgents

final class SideAgentsTests: XCTestCase {
    func testBalancePrecedenceAndBounds() {
        XCTAssertEqual(Balance(8, 90).level, 8)
        XCTAssertEqual(Balance(0, 70).level, 0)
        XCTAssertEqual(Balance(nil, 29).level, 29)
        XCTAssertEqual(Balance(101, -1), .empty)
        XCTAssertEqual(Balance(90, 19).band, .low)
        XCTAssertEqual(Balance(90, 20).band, .medium)
        XCTAssertEqual(Balance(8, 50).band, .high)
        XCTAssertEqual(Balance(10, nil).band, .unknown)
    }

    func testNetworkDebounceAndRecovery() {
        var state = ReachabilityState()
        state.record(false)
        XCTAssertFalse(state.unavailable)
        state.record(false)
        XCTAssertTrue(state.unavailable)
        state.record(true)
        XCTAssertFalse(state.unavailable)
        XCTAssertEqual(state.failures, 0)
    }

    func testServiceRoutingAndProbePolicy() {
        XCTAssertEqual(NetworkTarget(bundleID: Agents.codex), .codex)
        XCTAssertEqual(NetworkTarget(bundleID: Agents.anti), .antigravity)
        XCTAssertEqual(NetworkTarget(bundleID: "com.google.GeminiMacOS"), .gemini)
        XCTAssertEqual(NetworkTarget(bundleID: "org.example.App"), .internet)
        XCTAssertTrue(NetworkTarget.codex.accepts(401))
        XCTAssertFalse(NetworkTarget.gemini.accepts(407))
        XCTAssertFalse(NetworkTarget.internet.accepts(302))
        XCTAssertFalse(NetworkTarget.antigravity.accepts(503))
    }

    func testCodexNotificationScope() {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = Date()
        func matches(_ kind: String, offset: Double = 0) -> Bool {
            let stamp = parser.string(from: date.addingTimeInterval(offset))
            let line = "\(stamp) [desktop-notifications] show notification actionCount=0 kind=\(kind) id=fixture"
            return RequestWatcher.notification(line, since: date.addingTimeInterval(-20))
        }
        XCTAssertTrue(matches("question"))
        XCTAssertTrue(matches("permission"))
        XCTAssertFalse(matches("permission", offset: -30))
        XCTAssertFalse(matches("turn-complete"))
    }

    func testAntigravityWaitingSteps() {
        func matches(_ bytes: [UInt8]) -> Bool {
            bytes.withUnsafeBytes { StepFlags.needsAction($0) }
        }
        XCTAssertTrue(matches([0x42, 6, 10, 4, 8, 0x15, 0x20, 9]))
        XCTAssertFalse(matches([0x42, 6, 10, 4, 8, 0x15, 0x20, 3]))
        XCTAssertFalse(matches([0x42, 6, 10]))
        XCTAssertFalse(matches([]))
    }

    func testQuotaRefreshOnChangeAndTimeout() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let db = home.appendingPathComponent("fixture")
        var gate = QuotaGate()
        let now = Date()
        let expected = [Balance(77, 50)]
        func load(_ seconds: Double, force: Bool = false) -> [Balance]? {
            gate.update(
                home: home, paths: [db.path], now: now.addingTimeInterval(seconds),
                force: force
            ) { _ in expected }
        }
        XCTAssertEqual(load(0), expected)
        XCTAssertNil(load(2))
        try Data([0]).write(to: db)
        XCTAssertEqual(load(4), expected)
        XCTAssertNil(load(6))
        try Data([1]).write(to: URL(fileURLWithPath: db.path + "-wal"))
        XCTAssertEqual(load(8), expected)
        XCTAssertEqual(load(9, force: true), expected)
        XCTAssertEqual(load(130), expected)
    }

    func testTargetRoundTrip() throws {
        let original = LaunchTarget(name: "Example", bundleID: "org.example.App")
        let json = try JSONEncoder().encode([original])
        let items = try JSONDecoder().decode([LaunchTarget].self, from: json)
        XCTAssertEqual(items.first?.bundleID, original.bundleID)
        XCTAssertNil(items.first?.location)
    }
}
