import CoreGraphics
import Foundation
import ImageIO

struct Display: Decodable, Equatable {
    let id: UInt32
    let width: Int
    let height: Int
}

struct Status: Decodable {
    let active: Bool
    let display: Display?
}

func checkResolution(cli: String) throws {
    let run = FileManager.default.temporaryDirectory.appending(path: "offstage-resolution-\(UUID())")
    try FileManager.default.createDirectory(at: run, withIntermediateDirectories: false)
    print("分辨率验证产物：\(run.path)")

    @discardableResult
    func call(_ args: [String], save name: String) throws -> Data {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: cli)
        process.arguments = args
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try data.write(to: run.appending(path: name))
        guard process.terminationStatus == 0 else { throw Failure("offstage \(args[0]) 失败，见 \(name)。") }
        return data
    }

    func status(_ label: String) throws -> Display? {
        let data = try call(["status"], save: "\(label).json")
        let status = try JSONDecoder().decode(Status.self, from: data)
        return status.active ? status.display : nil
    }

    guard let start = try status("before"), let original = CGDisplayCopyDisplayMode(start.id),
          let modes = CGDisplayCopyAllDisplayModes(start.id, nil) as? [CGDisplayMode] else {
        throw Failure("请先启用 offstage 虚拟屏。")
    }
    let target = start.width == 1280 ? (1600, 900) : (1280, 720)
    guard let alternate = modes.first(where: { ($0.pixelWidth, $0.pixelHeight) == target }) else {
        throw Failure("虚拟屏未公布 \(target.0)×\(target.1) 模式。")
    }

    func physical() throws -> String {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(32, &ids, &count) == .success else { throw Failure("无法读取显示器配置。") }
        return ids.prefix(Int(count)).filter { $0 != start.id }.sorted().map { id in
            "\(id) \(CGDisplayBounds(id)) \(CGDisplayPixelsWide(id))×\(CGDisplayPixelsHigh(id)) main=\(CGDisplayIsMain(id)) mirror=\(CGDisplayMirrorsDisplay(id))"
        }.joined(separator: "\n")
    }

    let originalPhysical = try physical()
    try originalPhysical.write(to: run.appending(path: "before-physical.txt"), atomically: true, encoding: .utf8)

    func set(_ mode: CGDisplayMode) throws {
        let error = CGDisplaySetDisplayMode(start.id, mode, nil)
        guard error == .success else {
            throw Failure("无法切换到 \(mode.pixelWidth)×\(mode.pixelHeight)，Core Graphics 错误 \(error.rawValue)。")
        }
    }

    func verify(_ expected: Display, label: String) throws {
        for _ in 0..<20 {
            if try status(label) == expected {
                let layout = try physical()
                try layout.write(to: run.appending(path: "\(label)-physical.txt"), atomically: true, encoding: .utf8)
                guard layout == originalPhysical else { throw Failure("物理屏配置发生了变化。") }
                let png = run.appending(path: "\(label).png")
                try call(["screenshot", "-o", png.path], save: "\(label)-capture.json")
                guard let source = CGImageSourceCreateWithURL(png as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                      (image.width, image.height) == (expected.width, expected.height) else {
                    throw Failure("截图尺寸与虚拟屏不符，见 \(label).png。")
                }
                print("虚拟屏状态和 PNG 均为 \(image.width)×\(image.height)，物理屏配置保持原样。")
                return
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw Failure("offstage 未报告 \(expected.width)×\(expected.height)，见 \(label).json。")
    }

    try set(alternate)
    let changed = Result {
        try verify(Display(id: start.id, width: target.0, height: target.1), label: "changed")
    }
    try set(original)
    try verify(start, label: "restored")
    try changed.get()
}

struct Failure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

do {
    guard CommandLine.arguments.count == 2 else {
        throw Failure("用法：swift scripts/check-resolution.swift /path/to/offstage")
    }
    try checkResolution(cli: CommandLine.arguments[1])
} catch {
    let message = (error as? Failure)?.message ?? error.localizedDescription
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}
