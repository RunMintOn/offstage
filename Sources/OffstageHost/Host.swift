import AppKit
import OffstageProtocol

@MainActor
final class Host {
    let displays = Displays()
    let windows = Windows()
    let recordings = Recordings()
    let handoffs = Handoffs()
    private lazy var workbench = Workbench(displays: displays, recordings: recordings)
    private var stopping = false
    private var recoveryPending: Bool
    var showPermissions: (() -> Void)?

    init() { recoveryPending = windows.hasManagedWindows }

    var workbenchPortInUse: Bool { workbench.portInUse }

    func restoreWorkbench() async { await workbench.restore() }

    func handle(_ request: Request) async -> Reply {
        do {
            switch request.command {
            case .status:
                var reply = Reply()
                reply.display = displays.info
                reply.active = reply.display != nil
                reply.displaysHaveSeparateSpaces = NSScreen.screensHaveSeparateSpaces
                reply.permissions = .current
                reply.recording = recordings.active
                return reply
            case .permissions:
                guard let showPermissions else {
                    throw OffstageError("menu_unavailable", "Open offstage.app to show the permissions panel.", "请打开 offstage.app 后再显示授权面板。")
                }
                showPermissions()
                var reply = Reply()
                reply.permissions = .current
                return reply
            case .enable:
                try requireRunning()
                return try await enable()
            case .disable, .rebuild:
                try requireRunning()
                if request.command == .rebuild { try displays.checkCooldown() }
                guard !handoffs.operating else {
                    throw OffstageError("window_busy", "An Agent operation is still running. Wait for it to finish before disabling or rebuilding the display.", "有 Agent 操作尚未结束。操作结束后可停用或重建。")
                }
                stopping = true
                defer { stopping = false }
                var reply = Reply()
                reply.recording = try await recordings.stopIfActive()
                reply.windows = try windows.restoreAll(avoiding: displays.id)
                try displays.disable()
                handoffs.clear()
                recoveryPending = false
                if request.command == .rebuild { reply.display = try await displays.enable() }
                return reply
            case .windows:
                var reply = Reply()
                reply.windows = listedWindows()
                reply.handoffs = handoffs.statuses
                return reply
            case .wait:
                let app = try required(request.app)
                let clock = ContinuousClock()
                let deadline = clock.now.advanced(by: .seconds(request.timeout ?? 10))
                repeat {
                    let matches = windows.matching(app)
                    if !matches.isEmpty {
                        var reply = Reply()
                        reply.windows = matches
                        return reply
                    }
                    try await Task.sleep(for: .milliseconds(125))
                } while clock.now < deadline
                throw OffstageError("window_timeout", "Timed out waiting for a window from \(app).", "等待 \(app) 的窗口超时。")
            case .place:
                try requireRunning()
                let display = try activeDisplay()
                let candidates: [WindowInfo]
                if let id = request.window {
                    candidates = windows.list().filter { $0.id == id }
                } else {
                    candidates = windows.matching(try required(request.app))
                }
                guard !candidates.isEmpty else { throw OffstageError("window_missing", "No visible window matched.", "找不到可见的目标窗口。") }
                guard candidates.count == 1 else {
                    var reply = Reply(error: OffstageError("window_ambiguous", "Multiple windows matched. Specify a window ID.", "找到多个窗口，请指定窗口 ID。"))
                    reply.windows = candidates
                    return reply
                }
                let window = candidates[0]
                try handoffs.requireReady(window.id)
                var reply = Reply()
                reply.windows = [try windows.place(window, on: display)]
                return reply
            case .release:
                try requireRunning()
                let id = try required(request.window)
                try handoffs.requireReady(id)
                var reply = Reply()
                let window = try returnWindow(id)
                handoffs.forget(id)
                reply.windows = window.map { [$0] } ?? []
                return reply
            case .handoffBegin:
                try requireRunning()
                let id = try required(request.window)
                let (operation, window) = try handoffs.begin(id) {
                    try windows.checkOperationTarget(id, on: activeDisplay())
                }
                var reply = Reply()
                reply.operation = operation
                reply.windows = [window]
                reply.handoffRevision = handoffs.revision(for: id)
                return reply
            case .handoffEnd:
                let id = try required(request.window)
                let window = try handoffs.end(id, token: required(request.operation), release: returnWindow)
                return handoffReply(id, window: window)
            case .handoffTake:
                try requireRunning()
                let id = try required(request.window)
                let window = try handoffs.take(id, release: returnWindow)
                return handoffReply(id, window: window)
            case .handoffResume:
                try requireRunning()
                let id = try required(request.window)
                let display = try activeDisplay()
                let window = try handoffs.resume(id) { previous in
                    guard let current = windows.list().first(where: { $0.id == id && $0.pid == previous.pid }) else {
                        throw OffstageError("window_missing", "Window \(id) is currently unavailable for handoff.", "交接的窗口 \(id) 当前不可见。")
                    }
                    return try windows.place(current, on: display)
                }
                return handoffReply(id, window: window)
            case .screenshot:
                let display = try activeDisplay()
                let path = try required(request.path)
                let target: WindowInfo?
                if let id = request.window {
                    guard let window = windows.list().first(where: { $0.id == id }) else {
                        throw OffstageError("window_missing", "Window \(id) was not found.", "找不到窗口 \(id)。")
                    }
                    target = window
                } else {
                    target = nil
                }
                try await Capture.screenshot(display: display, window: target, path: path)
                var reply = Reply()
                reply.path = path
                return reply
            case .recordStart:
                try requireRunning()
                var reply = Reply()
                reply.recording = try await recordings.start(on: activeDisplay())
                return reply
            case .recordStop:
                var reply = Reply()
                let recording = try await recordings.stop()
                reply.recording = recording
                reply.path = recording.path
                return reply
            case .recordings:
                var reply = Reply()
                reply.recordings = recordings.recent()
                return reply
            case .mark:
                var reply = Reply()
                reply.step = try await recordings.mark(required(request.summary), display: activeDisplay())
                return reply
            case .workbench:
                var reply = Reply()
                reply.url = try await workbench.start()
                return reply
            }
        } catch {
            return Reply(error: error as? OffstageError ?? OffstageError("operation_failed", OffstageError.systemMessage(error)))
        }
    }

    func activeDisplay() throws -> DisplayInfo {
        if displays.creating { throw OffstageError("display_busy", "The virtual display is starting.", "虚拟屏正在建立。") }
        guard let display = displays.info else {
            throw OffstageError("display_inactive", "Enable the offstage virtual display first.", "请先启用 offstage 虚拟显示器。")
        }
        return display
    }

    private func enable() async throws -> Reply {
        let display = try await displays.enable()
        var reply = Reply()
        reply.display = display
        if recoveryPending {
            reply.windows = try windows.restoreAll(avoiding: display.id)
            recoveryPending = false
        }
        return reply
    }

    func listedWindows() -> [WindowInfo] {
        let visible = windows.list()
        handoffs.discardClosed(from: visible, exists: windows.exists)
        return visible
    }

    func recoverHandoff(_ id: UInt32, token: UUID) throws {
        try requireRunning()
        _ = try handoffs.recover(id, token: token, release: returnWindow)
    }

    private func returnWindow(_ id: UInt32) throws -> WindowInfo? {
        try windows.release(id, avoiding: displays.id)
    }

    private func handoffReply(_ id: UInt32, window: WindowInfo?) -> Reply {
        var reply = Reply()
        reply.handoffs = handoffs.status(for: id).map { [$0] } ?? []
        reply.handoffRevision = handoffs.revision(for: id)
        reply.windows = window.map { [$0] } ?? []
        return reply
    }

    private func requireRunning() throws {
        guard !stopping, !displays.creating else {
            throw OffstageError("display_busy", "The virtual display is starting, stopping, or rebuilding.", "虚拟屏正在建立、停用或重建。")
        }
    }

    private func required<T>(_ argument: T?) throws -> T {
        guard let argument else { throw OffstageError("usage", "A required command argument is missing.", "缺少命令参数。") }
        return argument
    }
}

@main
@MainActor
struct HostMain {
    static func main() {
        do {
            let host = Host()
            let server = try ControlServer { await host.handle($0) }
            try String(getpid()).write(to: LocalControl.directory.appending(path: "host.pid"),
                                       atomically: true, encoding: .utf8)
            let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
            signal(SIGTERM, SIG_IGN)
            terminate.setEventHandler {
                Task { @MainActor in
                    let reply = await host.handle(Request(.disable))
                    if let error = reply.error { report(error) }
                    exit(reply.ok ? 0 : 1)
                }
            }
            terminate.resume()
            Task { await host.restoreWorkbench() }

            withExtendedLifetime((server, terminate)) {
                if CommandLine.arguments.contains("--headless") {
                    RunLoop.main.run()
                } else {
                    let app = NSApplication.shared
                    let menu = Menu(host: host, inactive: CommandLine.arguments.contains("--inactive"),
                                    openPermissions: CommandLine.arguments.contains("--permissions"))
                    app.setActivationPolicy(.accessory)
                    app.delegate = menu
                    withExtendedLifetime(menu) { app.run() }
                }
            }
        } catch {
            report(error)
            exit(1)
        }
    }

    static func report(_ error: Error) {
        FileHandle.standardError.write(Data((OffstageError.systemMessage(error) + "\n").utf8))
    }
}
