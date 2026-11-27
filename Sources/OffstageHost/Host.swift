import AppKit
import OffstageProtocol

@MainActor
final class Host {
    let displays = Displays()
    let windows = Windows()
    let recordings = Recordings()
    private lazy var workbench = Workbench(displays: displays, recordings: recordings)
    var showPermissions: (() -> Void)?

    func handle(_ request: Request) async -> Reply {
        do {
            switch request.command {
            case .status:
                var reply = Reply()
                reply.active = displays.info != nil
                reply.display = displays.info
                reply.permissions = .current
                reply.recording = recordings.active
                return reply
            case .permissions:
                guard let showPermissions else {
                    throw OffstageError("menu_unavailable", "请打开 offstage.app 后再显示授权面板。")
                }
                showPermissions()
                var reply = Reply()
                reply.permissions = .current
                return reply
            case .enable:
                var reply = Reply()
                reply.display = try await displays.enable()
                return reply
            case .disable, .rebuild:
                if request.command == .rebuild { try displays.checkCooldown() }
                var reply = Reply()
                reply.recording = try await recordings.stopIfActive()
                reply.windows = try windows.restoreAll(avoiding: displays.info?.id)
                try displays.disable()
                if request.command == .rebuild { reply.display = try await displays.enable() }
                return reply
            case .windows:
                var reply = Reply()
                reply.windows = windows.list()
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
                throw OffstageError("window_timeout", "等待 \(app) 的窗口超时。")
            case .place:
                let display = try activeDisplay()
                let candidates: [WindowInfo]
                if let id = request.window {
                    candidates = windows.list().filter { $0.id == id }
                } else {
                    candidates = windows.matching(try required(request.app))
                }
                guard !candidates.isEmpty else { throw OffstageError("window_missing", "找不到可见的目标窗口。") }
                guard candidates.count == 1 else {
                    var reply = Reply(error: OffstageError("window_ambiguous", "找到多个窗口，请指定窗口 ID。"))
                    reply.windows = candidates
                    return reply
                }
                var reply = Reply()
                reply.windows = [try windows.place(candidates[0], on: display)]
                return reply
            case .release:
                var reply = Reply()
                let window = try windows.release(required(request.window), avoiding: displays.info?.id)
                reply.windows = window.map { [$0] } ?? []
                return reply
            case .screenshot:
                let display = try activeDisplay()
                let path = try required(request.path)
                let target: WindowInfo?
                if let id = request.window {
                    guard let window = windows.list().first(where: { $0.id == id }) else {
                        throw OffstageError("window_missing", "找不到窗口 \(id)。")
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
            return Reply(error: error as? OffstageError ?? OffstageError("operation_failed", error.localizedDescription))
        }
    }

    func activeDisplay() throws -> DisplayInfo {
        guard let display = displays.info else {
            throw OffstageError("display_inactive", "请先启用 offstage 虚拟显示器。")
        }
        return display
    }

    private func required<T>(_ argument: T?) throws -> T {
        guard let argument else { throw OffstageError("usage", "缺少命令参数。") }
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
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    }
}
