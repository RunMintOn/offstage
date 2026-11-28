import Foundation
import OffstageProtocol

@MainActor
final class Handoffs {
    private enum Phase {
        case operating(UUID)
        case waiting(UUID?)
        case taken(WindowInfo)

        var state: WindowHandoff.State {
            switch self {
            case .operating: .operating
            case .waiting: .waiting
            case .taken: .taken
            }
        }

        var token: UUID? {
            switch self {
            case .operating(let token): token
            case .waiting(let token): token
            case .taken: nil
            }
        }
    }

    private var phases: [UInt32: Phase] = [:]
    private var revisions: [UInt32: UUID] = [:]

    var statuses: [WindowHandoff] { phases.keys.sorted().compactMap(status(for:)) }
    var takenWindows: [WindowInfo] {
        phases.keys.sorted().compactMap {
            if case .taken(let window) = phases[$0] { return window }
            return nil
        }
    }
    var operating: Bool {
        phases.values.contains { $0.token != nil }
    }

    func status(for id: UInt32) -> WindowHandoff? {
        phases[id].map { WindowHandoff(window: id, state: $0.state) }
    }

    func revision(for id: UInt32) -> UUID? { revisions[id] }
    func operation(for id: UInt32) -> UUID? { phases[id]?.token }

    func requireReady(_ id: UInt32) throws {
        switch phases[id] {
        case .operating:
            throw OffstageError("window_busy", "An Agent operation on window \(id) is still running.", "窗口 \(id) 的 Agent 操作尚未结束。")
        case .waiting, .taken:
            throw OffstageError("handoff_paused", "Window \(id) is paused for handoff. Wait for the user to resume it.", "窗口 \(id) 正在交接，请等待用户选择继续。")
        case nil: break
        }
    }

    func begin(_ id: UInt32) throws -> UUID { try begin(id) {}.0 }

    func begin<T>(_ id: UInt32, validate: () throws -> T) throws -> (UUID, T) {
        try requireReady(id)
        let target = try validate()
        let token = UUID()
        phases[id] = .operating(token)
        return (token, target)
    }

    @discardableResult
    func end(_ id: UInt32, token: UUID, release: (UInt32) throws -> WindowInfo?) throws -> WindowInfo? {
        switch phases[id] {
        case .operating(let current) where current == token:
            phases[id] = nil
            return nil
        case .waiting(let current) where current == token:
            phases[id] = .waiting(nil)
            return try take(id, release: release)
        default:
            throw OffstageError("operation_mismatch", "No operation on window \(id) matches this token.", "窗口 \(id) 没有与该凭证匹配的操作。")
        }
    }

    func take(_ id: UInt32, release: (UInt32) throws -> WindowInfo?) throws -> WindowInfo? {
        switch phases[id] {
        case .operating(let token):
            phases[id] = .waiting(token)
            return nil
        case .waiting(.some):
            return nil
        case .taken(let window):
            return window
        case .waiting(nil), nil:
            let window = try release(id)
            phases[id] = window.map(Phase.taken)
            if window == nil { revisions[id] = nil }
            return window
        }
    }

    func recover(_ id: UInt32, token: UUID, release: (UInt32) throws -> WindowInfo?) throws -> WindowInfo? {
        guard operation(for: id) == token else {
            throw OffstageError("operation_mismatch", "The operation on window \(id) changed. Check the handoff status again.", "窗口 \(id) 的操作已变化，请重新查看交接状态。")
        }
        phases[id] = .waiting(nil)
        return try take(id, release: release)
    }

    func resume(_ id: UInt32, place: (WindowInfo) throws -> WindowInfo) throws -> WindowInfo {
        guard case .taken(let window) = phases[id] else {
            throw OffstageError("handoff_not_taken", "Window \(id) has not been taken back by the user.", "窗口 \(id) 尚未交给用户。")
        }
        let placed = try place(window)
        phases[id] = nil
        revisions[id] = UUID()
        return placed
    }

    func forget(_ id: UInt32) {
        phases[id] = nil
        revisions[id] = nil
    }

    func clear() {
        phases.removeAll()
        revisions.removeAll()
    }

    func discardClosed(from visible: [WindowInfo], exists: (WindowInfo) -> Bool) {
        for window in takenWindows where !visible.contains(where: { $0.id == window.id && $0.pid == window.pid }) {
            if !exists(window) { forget(window.id) }
        }
    }
}
