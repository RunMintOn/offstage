import AVFoundation
import Foundation
import OffstageProtocol
import ScreenCaptureKit

@MainActor
final class Recordings {
    private let root = LocalControl.directory.appending(path: "recordings")
    private var current: RecordingInfo?
    private var capture: RecordingCapture?

    var active: RecordingInfo? {
        guard var info = current else { return nil }
        if info.state == .recording { info.duration = capture?.elapsed ?? 0 }
        return info
    }

    func start(on display: DisplayInfo) async throws -> RecordingInfo {
        guard current == nil else {
            throw OffstageError("recording_active", "A recording is already in progress or waiting to be saved.", "已有录屏正在进行或等待保存。")
        }
        let id = UUID()
        let directory = folder(id)
        var info = RecordingInfo(id: id, path: directory.appending(path: "video.mp4").path)
        current = info
        do {
            let filter = try await Capture.filter(display: display)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try persist(info)
            let driver = RecordingCapture(display: display, filter: filter, path: info.path) { [weak self] error in
                self?.failed(id, error: error)
            }
            capture = driver
            try await driver.start()
            guard current?.id == id else { throw interrupted }
            info.state = .recording
            current = info
            try persist(info)
            return info
        } catch {
            if let driver = capture { try? await driver.stop() }
            failed(id, error: OffstageError.systemMessage(error))
            throw error
        }
    }

    func stopIfActive() async throws -> RecordingInfo? {
        if current == nil { return nil }
        return try await stop()
    }

    func stop() async throws -> RecordingInfo {
        guard var info = active else { throw OffstageError("recording_inactive", "There is no active recording.", "当前没有录屏。") }
        guard info.state == .recording, let driver = capture else {
            throw OffstageError("recording_busy", "The recording is starting or being saved.", "录屏正在准备或保存。")
        }
        info.state = .finishing
        current = info
        do {
            try await driver.stop()
            let duration = try await AVURLAsset(url: URL(filePath: info.path)).load(.duration)
            info.duration = duration.seconds
            if let steps = current?.steps { info.steps = steps }
            info.steps = info.steps.map { clamped($0, to: info.duration) }
            info.state = .saved
            try persist(info)
            capture = nil
            current = nil
            return info
        } catch {
            failed(info.id, error: OffstageError.systemMessage(error))
            throw error
        }
    }

    func recent() -> [RecordingInfo] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var recordings = folders.compactMap { folder -> RecordingInfo? in
            let file = folder.appending(path: "recording.json")
            guard let data = try? Data(contentsOf: file),
                  var info = try? JSONDecoder().decode(RecordingInfo.self, from: data) else { return nil }
            if let active, active.id == info.id { return active }
            if [.starting, .recording, .finishing].contains(info.state) {
                info.state = .interrupted
                info.error = "offstage closed before the previous recording finished."
            }
            return info
        }
        if let active, !recordings.contains(where: { $0.id == active.id }) { recordings.append(active) }
        return recordings.sorted { $0.started > $1.started }
    }

    func standaloneSteps() -> [Step] {
        let path = root.appending(path: "steps")
        let files = (try? FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let data = try? Data(contentsOf: file) else { return nil }
            return try? JSONDecoder().decode(Step.self, from: data)
        }.sorted { $0.time > $1.time }
    }

    func mark(_ summary: String, display: DisplayInfo) async throws -> Step {
        let recording = current.flatMap { $0.state == .recording ? $0 : nil }
        let driver = recording == nil ? nil : capture
        let id = UUID().uuidString
        let directory = recording.map { folder($0.id) } ?? root.appending(path: "steps")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let path = directory.appending(path: "\(id).png").path
        let image = try await Capture.image(display: display, maxWidth: display.width)
        var step = Step(summary: summary, time: Date(), imagePath: path, videoOffset: driver?.elapsed)
        try Capture.encode(image, as: .png).write(to: URL(filePath: path), options: .atomic)
        if let recording {
            if var info = current, info.id == recording.id {
                info.steps.append(step)
                try persist(info)
                current = info
            } else if var info = recent().first(where: { $0.id == recording.id }) {
                if info.state == .saved { step = clamped(step, to: info.duration) }
                info.steps.append(step)
                try persist(info)
            }
        } else {
            try JSONEncoder().encode(step).write(to: directory.appending(path: "\(id).json"), options: .atomic)
        }
        return step
    }

    private func folder(_ id: UUID) -> URL { root.appending(path: id.uuidString) }

    private func persist(_ info: RecordingInfo) throws {
        try JSONEncoder().encode(info).write(to: folder(info.id).appending(path: "recording.json"), options: .atomic)
    }

    private func clamped(_ step: Step, to duration: Double) -> Step {
        guard let offset = step.videoOffset, offset >= duration else { return step }
        return Step(summary: step.summary, time: step.time, imagePath: step.imagePath,
                    videoOffset: max(0, duration - 1.0 / 30))
    }

    private func failed(_ id: UUID, error: String) {
        guard var info = active, info.id == id else { return }
        info.state = .interrupted
        info.error = error
        try? persist(info)
        current = nil
        capture = nil
    }
}

private let interrupted = OffstageError("recording_interrupted", "The recording was interrupted before it could start or be saved.", "录屏在准备或保存前已中断。")

@MainActor
private final class RecordingCapture: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    private var stream: SCStream!
    private var output: SCRecordingOutput!
    private let failed: (String) -> Void
    private var startWaiter: CheckedContinuation<Void, any Error>?
    private var finishWaiter: CheckedContinuation<Void, any Error>?
    private var startedAt: ContinuousClock.Instant?
    private var stopping = false
    private var result: Result<Void, any Error>?

    init(display: DisplayInfo, filter: SCContentFilter, path: String, failed: @escaping (String) -> Void) {
        self.failed = failed
        super.init()
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.showsCursor = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        stream = SCStream(filter: filter, configuration: config, delegate: self)
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = URL(filePath: path)
        output = SCRecordingOutput(configuration: recording, delegate: self)
    }

    var elapsed: Double {
        guard let startedAt else { return 0 }
        let time = startedAt.duration(to: .now).components
        return Double(time.seconds) + Double(time.attoseconds) / 1e18
    }

    func start() async throws {
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        if let result {
            try result.get()
            throw interrupted
        }
        if startedAt == nil { try await withCheckedThrowingContinuation { startWaiter = $0 } }
    }

    func stop() async throws {
        stopping = true
        try await stream.stopCapture()
        if let result { return try result.get() }
        try await withCheckedThrowingContinuation { finishWaiter = $0 }
    }

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        let time = ContinuousClock.now
        Task { @MainActor in
            startedAt = time
            startWaiter?.resume()
            startWaiter = nil
        }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in complete(.success(())) }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        Task { @MainActor in complete(.failure(error)) }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in complete(.failure(error)) }
    }

    private func complete(_ result: Result<Void, any Error>) {
        guard self.result == nil else { return }
        self.result = result
        finishWaiter?.resume(with: result)
        finishWaiter = nil
        if case .failure(let error) = result {
            startWaiter?.resume(throwing: error)
            startWaiter = nil
            failed(OffstageError.systemMessage(error))
        } else if !stopping {
            startWaiter?.resume(throwing: interrupted)
            self.startWaiter = nil
            failed(interrupted.message)
        }
    }
}
