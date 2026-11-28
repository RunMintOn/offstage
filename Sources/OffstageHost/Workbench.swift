import Foundation
import Network
import OffstageProtocol

@MainActor
final class Workbench {
    private let displays: Displays
    private let recordings: Recordings
    private let portFile = LocalControl.directory.appending(path: "workbench-port")
    private var savedPort: UInt16?
    private(set) var portInUse = false
    private var server: WorkbenchServer?
    private var opening: Task<URL, any Error>?
    private var address: URL?
    private var capturing: Task<Data, any Error>?

    init(displays: Displays, recordings: Recordings) {
        self.displays = displays
        self.recordings = recordings
        savedPort = (try? String(contentsOf: portFile, encoding: .utf8)).flatMap(UInt16.init)
    }

    func restore() async {
        guard let savedPort else { return }
        _ = try? await listen(on: savedPort)
    }

    func start() async throws -> URL {
        let port = portInUse ? nil : savedPort
        do {
            return try await listen(on: port)
        } catch let error as NWError where port != nil && error == .posix(.EADDRINUSE) {
            return try await listen(on: nil)
        }
    }

    private func listen(on port: UInt16?) async throws -> URL {
        if let address { return address }
        if let opening { return try await opening.value }
        let task = Task {
            defer { opening = nil }
            do {
                let newServer = try WorkbenchServer(port: port) { [weak self] path in
                    guard let self else { return .text("503 Service Unavailable", "offstage has quit.") }
                    return await self.route(path)
                }
                let endpoint = try await newServer.start()
                if savedPort != endpoint.port {
                    try String(endpoint.port).write(to: portFile, atomically: true, encoding: .utf8)
                    savedPort = endpoint.port
                }
                server = newServer
                address = endpoint.url
                portInUse = false
                return endpoint.url
            } catch let error as NWError where port != nil && error == .posix(.EADDRINUSE) {
                portInUse = true
                throw error
            }
        }
        opening = task
        return try await task.value
    }

    private func route(_ path: String) async -> WebResponse {
        switch path {
        case "/": asset("index", "html", "text/html; charset=utf-8")
        case "/workbench.css": asset("workbench", "css", "text/css; charset=utf-8")
        case "/workbench.js": asset("workbench", "js", "text/javascript; charset=utf-8")
        case "/api/state": state()
        case "/api/live.jpg": await frame()
        default: media(path)
        }
    }

    private func asset(_ name: String, _ ext: String, _ mime: String) -> WebResponse {
        let bundle = Bundle.main.url(forResource: "offstage_OffstageHost", withExtension: "bundle")
            .flatMap(Bundle.init(url:)) ?? Bundle.module
        if let file = bundle.url(forResource: name, withExtension: ext, subdirectory: "Workbench"),
           let contents = try? Data(contentsOf: file) {
            return WebResponse(type: mime, body: contents)
        }
        return .text("404 Not Found", ui("Workbench resource not found.", "找不到工作台资源。"))
    }

    private struct ViewState: Encodable {
        let language: String
        let display: DisplayInfo?
        let permissions: Permissions
        let active: Video?
        let recordings: [Video]
        let steps: [Marker]
    }

    private struct Video: Encodable {
        let id: UUID
        let started: Date
        let state: RecordingInfo.State
        let duration: Double
        let error: String?
        let videoURL: String?
        let steps: [Marker]

        init(_ recording: RecordingInfo) {
            id = recording.id
            started = recording.started
            state = recording.state
            duration = recording.duration
            error = recording.error
            videoURL = recording.state == .saved ? "/media/video/\(id.uuidString)" : nil
            steps = recording.steps.map(Marker.init)
        }
    }

    private struct Marker: Encodable {
        let summary: String
        let time: Date
        let imageURL: String
        let videoOffset: Double?

        init(_ step: Step) {
            summary = step.summary
            time = step.time
            imageURL = "/media/step/\(Workbench.imageID(step))"
            videoOffset = step.videoOffset
        }
    }

    private func inventory() -> ([RecordingInfo], [Step]) {
        (Array(recordings.recent().prefix(20)), Array(recordings.standaloneSteps().prefix(30)))
    }

    private func state() -> WebResponse {
        let (videos, steps) = inventory()
        let snapshot = ViewState(language: AppLanguage.selected().tag(),
                                 display: displays.info, permissions: .current, active: recordings.active.map(Video.init),
                                 recordings: videos.map(Video.init), steps: steps.map(Marker.init))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do { return WebResponse(type: "application/json", body: try encoder.encode(snapshot)) }
        catch { return .text("500 Internal Server Error", ui("Could not read workbench state.", "无法读取工作台状态。")) }
    }

    private func frame() async -> WebResponse {
        guard let display = displays.info else {
            return .text("409 Conflict", ui("The virtual display is off.", "虚拟屏已停用。"))
        }
        guard Permissions.current.screenRecording else {
            return .text("403 Forbidden", ui("Grant Screen Recording access first.", "请先授予屏幕录制权限。"))
        }
        do {
            if let capturing { return WebResponse(type: "image/jpeg", body: try await capturing.value) }
            let task = Task {
                let image = try await Capture.image(display: display, maxWidth: 1_280)
                guard displays.info?.id == display.id else {
                    throw OffstageError("display_changed", "The virtual display changed.", "虚拟屏已变化。")
                }
                return try Capture.encode(image, as: .jpeg)
            }
            capturing = task
            defer { capturing = nil }
            return WebResponse(type: "image/jpeg", body: try await task.value)
        } catch {
            return .text("503 Service Unavailable", uiMessage(error))
        }
    }

    private func media(_ path: String) -> WebResponse {
        let parts = path.split(separator: "/")
        guard parts.count == 3, parts[0] == "media", let id = UUID(uuidString: String(parts[2])) else {
            return .text("404 Not Found", ui("Page not found.", "找不到该页面。"))
        }
        let (videos, steps) = inventory()
        if parts[1] == "video", let video = videos.first(where: { $0.id == id && $0.state == .saved }) {
            return WebResponse(type: "video/mp4", file: URL(filePath: video.path))
        }
        if parts[1] == "step",
           let marker = (steps + videos.flatMap(\.steps)).first(where: { Self.imageID($0) == id.uuidString }) {
            return WebResponse(type: "image/png", file: URL(filePath: marker.imagePath))
        }
        return .text("404 Not Found", ui("Media file unavailable.", "媒体文件不可用。"))
    }

    nonisolated private static func imageID(_ step: Step) -> String {
        URL(filePath: step.imagePath).deletingPathExtension().lastPathComponent
    }
}
