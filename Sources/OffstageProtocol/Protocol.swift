import CoreGraphics
import Foundation

public struct OffstageError: Codable, LocalizedError, Sendable {
    public let code: String
    public let message: String
    public private(set) var simplifiedChinese: String?
    public var errorDescription: String? { message }

    private enum CodingKeys: String, CodingKey { case code, message }

    public init(_ code: String, _ message: String, _ simplifiedChinese: String? = nil) {
        self.code = code
        self.message = message
        self.simplifiedChinese = simplifiedChinese
    }

    public static func systemMessage(_ error: any Error) -> String {
        if let error = error as? OffstageError { return error.message }
        let error = error as NSError
        return "System error \(error.domain) (\(error.code))."
    }
}

public struct Request: Codable, Sendable {
    public enum Command: String, Codable, Sendable {
        case status, permissions, enable, disable, rebuild, windows, wait, place, release, screenshot
        case recordStart, recordStop, recordings, mark, workbench
        case handoffBegin, handoffEnd, handoffTake, handoffResume
    }

    public let command: Command
    public var window: UInt32?
    public var app: String?
    public var path: String?
    public var timeout: Double?
    public var summary: String?
    public var operation: UUID?

    public init(_ command: Command) { self.command = command }
}

public struct WindowHandoff: Codable, Sendable {
    public enum State: String, Codable, Sendable { case operating, waiting, taken }
    public let window: UInt32
    public let state: State

    public init(window: UInt32, state: State) {
        self.window = window
        self.state = state
    }
}

public struct DisplayInfo: Codable, Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let width: Int
    public let height: Int
    public init(id: UInt32, frame: CGRect, width: Int, height: Int) {
        self.id = id
        self.frame = frame
        self.width = width
        self.height = height
    }
}

public struct WindowInfo: Codable, Sendable {
    public let id: UInt32
    public let pid: Int32
    public let app: String
    public let bundleID: String?
    public let title: String?
    public let frame: CGRect
    public let displayID: UInt32?

    public init(id: UInt32, pid: Int32, app: String, bundleID: String?, title: String?,
                frame: CGRect, displayID: UInt32?) {
        self.id = id
        self.pid = pid
        self.app = app
        self.bundleID = bundleID
        self.title = title
        self.frame = frame
        self.displayID = displayID
    }
}

public struct Permissions: Codable, Sendable {
    public let accessibility: Bool
    public let screenRecording: Bool
    public init(accessibility: Bool, screenRecording: Bool) {
        self.accessibility = accessibility
        self.screenRecording = screenRecording
    }
}

public struct Step: Codable, Sendable {
    public let summary: String
    public let time: Date
    public let imagePath: String
    public let videoOffset: Double?

    public init(summary: String, time: Date, imagePath: String, videoOffset: Double?) {
        self.summary = summary
        self.time = time
        self.imagePath = imagePath
        self.videoOffset = videoOffset
    }
}

public struct RecordingInfo: Codable, Sendable {
    public enum State: String, Codable, Sendable { case starting, recording, finishing, saved, interrupted }
    public let id: UUID
    public let path: String
    public let started: Date
    public var state: State
    public var duration: Double
    public var error: String?
    public var steps: [Step]

    public init(id: UUID, path: String) {
        self.id = id
        self.path = path
        started = Date()
        state = .starting
        duration = 0
        steps = []
    }
}

public struct Reply: Codable, Sendable {
    public var ok: Bool
    public var error: OffstageError?
    public var active: Bool?
    public var display: DisplayInfo?
    public var displaysHaveSeparateSpaces: Bool?
    public var permissions: Permissions?
    public var windows: [WindowInfo]?
    public var path: String?
    public var recording: RecordingInfo?
    public var recordings: [RecordingInfo]?
    public var step: Step?
    public var url: URL?
    public var handoffs: [WindowHandoff]?
    public var operation: UUID?
    public var handoffRevision: UUID?

    public init(error: OffstageError? = nil) {
        self.ok = error == nil
        self.error = error
    }
}
