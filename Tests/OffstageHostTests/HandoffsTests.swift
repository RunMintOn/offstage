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

    @Test func recoveryRejectsStaleConfirmationAndLateCompletion() throws {
        let handoffs = Handoffs()
        let finished = try handoffs.begin(window.id)
        try handoffs.end(window.id, token: finished) { _ in nil }
        let stuck = try handoffs.begin(window.id)
        let other = try handoffs.begin(32)
        var returns = [UInt32]()
        func release(_ id: UInt32) -> WindowInfo? {
            returns.append(id)
            return window
        }

        #expect(throws: OffstageError.self) { try handoffs.recover(window.id, token: finished, release: release) }
        #expect(returns.isEmpty)
        _ = try handoffs.take(window.id, release: release)
        #expect(returns.isEmpty)
        let recovered = try handoffs.recover(window.id, token: stuck, release: release)
        #expect(recovered?.id == window.id)
        #expect(handoffs.status(for: window.id)?.state == .taken)
        #expect(throws: OffstageError.self) { try handoffs.end(window.id, token: stuck, release: release) }
        #expect(returns == [window.id])
        #expect(handoffs.status(for: 32)?.state == .operating)
        try handoffs.end(32, token: other, release: release)
        #expect(!handoffs.operating)
    }

    @Test func failedRecoveryReleasesTheTokenAndCanBeRetriedWithNormalTake() throws {
        let handoffs = Handoffs()
        let token = try handoffs.begin(window.id)
        #expect(throws: OffstageError.self) {
            try handoffs.recover(window.id, token: token) { _ in throw OffstageError("window_position", "test") }
        }
        #expect(!handoffs.operating)
        #expect(handoffs.status(for: window.id)?.state == .waiting)
        #expect(throws: OffstageError.self) { try handoffs.begin(window.id) }
        let returned = try handoffs.take(window.id) { _ in window }
        #expect(returned?.id == window.id)
        #expect(handoffs.status(for: window.id)?.state == .taken)
    }
}
