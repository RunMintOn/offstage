import OffstageProtocol
import Testing
@testable import OffstageHost

@MainActor
struct HandoffsTests {
    private let window = WindowInfo(id: 31, pid: 131, app: "Fixture", bundleID: nil, title: nil,
                                    frame: .init(x: 20, y: 30, width: 420, height: 260), displayID: 1)

    @Test func takeWaitsForMatchingOperationThenRequiresExplicitResume() throws {
        let handoffs = Handoffs()
        let token = try handoffs.begin(window.id)
        #expect(handoffs.revision(for: window.id) == nil)
        let other = try handoffs.begin(32)
        var returns = [UInt32]()
        func release(_ id: UInt32) throws -> WindowInfo? {
            returns.append(id)
            return window
        }

        let pending = try handoffs.take(window.id, release: release)
        #expect(pending == nil)
        #expect(returns.isEmpty)
        #expect(handoffs.status(for: window.id)?.state == .waiting)
        #expect(throws: OffstageError.self) { try handoffs.begin(window.id) }
        #expect(throws: OffstageError.self) { try handoffs.end(window.id, token: other, release: release) }
        #expect(returns.isEmpty)

        try handoffs.end(32, token: other, release: release)
        let returned = try handoffs.end(window.id, token: token, release: release)
        #expect(returned?.frame == window.frame)
        #expect(returns == [window.id])
        #expect(handoffs.status(for: window.id)?.state == .taken)
        #expect(throws: OffstageError.self) { try handoffs.begin(window.id) }

        let placed = try handoffs.resume(window.id) { original in
            #expect(original.id == window.id && original.pid == window.pid)
            return WindowInfo(id: original.id, pid: original.pid, app: original.app, bundleID: nil,
                              title: nil, frame: .init(x: 2000, y: 20, width: 420, height: 260), displayID: 2)
        }
        #expect(placed.displayID == 2)
        #expect(handoffs.status(for: window.id) == nil)
        _ = try handoffs.begin(window.id)
        #expect(handoffs.revision(for: window.id) != nil)
    }

    @Test func failedTakeKeepsAgentPausedAndCanBeRetried() throws {
        let handoffs = Handoffs()
        let token = try handoffs.begin(window.id)
        func denied(_: UInt32) throws -> WindowInfo? { throw OffstageError("window_position", "test") }
        _ = try handoffs.take(window.id, release: denied)
        #expect(throws: OffstageError.self) { try handoffs.end(window.id, token: token, release: denied) }
        #expect(handoffs.status(for: window.id)?.state == .waiting)
        #expect(throws: OffstageError.self) { try handoffs.begin(window.id) }
        #expect(try handoffs.take(window.id) { _ in window }?.id == window.id)
        #expect(handoffs.status(for: window.id)?.state == .taken)
    }
}
