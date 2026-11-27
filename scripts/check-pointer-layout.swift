import AppKit

enum Placement: String {
    case inspect, control, topLeft = "top-left", topRight = "top-right"
    case bottomLeft = "bottom-left", bottomRight = "bottom-right"

    func frame(for virtual: CGRect, beside physical: CGRect) -> CGRect {
        switch self {
        case .inspect, .control: virtual
        case .topLeft:
            CGRect(origin: CGPoint(x: physical.minX - virtual.width, y: physical.minY - virtual.height),
                   size: virtual.size)
        case .topRight:
            CGRect(origin: CGPoint(x: physical.maxX, y: physical.minY - virtual.height), size: virtual.size)
        case .bottomLeft:
            CGRect(origin: CGPoint(x: physical.minX - virtual.width, y: physical.maxY), size: virtual.size)
        case .bottomRight:
            CGRect(origin: CGPoint(x: physical.maxX, y: physical.maxY), size: virtual.size)
        }
    }
}

struct ProbeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor
func checkPointerLayout() throws {
    let args = CommandLine.arguments.dropFirst()
    guard let mode = Placement(rawValue: args.first ?? "inspect"), args.count <= 2,
          let seconds = Int(args.dropFirst().first ?? "30"), (5...120).contains(seconds) else {
        throw ProbeError("用法 swift scripts/check-pointer-layout.swift [inspect|control|top-left|top-right|bottom-left|bottom-right] [5–120 秒]")
    }
    let screens = NSScreen.screens
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    guard screens.count == 2,
          let virtual = screens.first(where: { $0.localizedName == "offstage" }),
          let physical = screens.first(where: { $0 !== virtual }),
          let id = (virtual.deviceDescription[key] as? NSNumber)?.uint32Value,
          let physicalID = (physical.deviceDescription[key] as? NSNumber)?.uint32Value,
          CGMainDisplayID() == physicalID,
          CGDisplayIsInMirrorSet(id) == 0, CGDisplayIsInMirrorSet(physicalID) == 0 else {
        throw ProbeError("这项实验要求一块主显示器和已启用的 offstage 扩展显示器。")
    }
    let initial = CGDisplayBounds(id)
    let physicalFrame = CGDisplayBounds(physicalID)
    print("物理屏 \(physicalFrame)，offstage \(initial)")
    if mode == .inspect { return }

    let target = mode.frame(for: initial, beside: physicalFrame)
    if target != initial {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else {
            throw ProbeError("无法开始临时显示器配置。")
        }
        let configure = CGConfigureDisplayOrigin(configuration, id, Int32(target.minX), Int32(target.minY))
        guard configure == .success else {
            CGCancelDisplayConfiguration(configuration)
            throw ProbeError("系统拒绝设置 offstage 坐标（\(configure.rawValue)）。")
        }
        let complete = CGCompleteDisplayConfiguration(configuration, .forAppOnly)
        guard complete == .success else {
            throw ProbeError("系统未应用临时布局（\(complete.rawValue)）。")
        }
        Thread.sleep(forTimeInterval: 0.2)
        guard CGDisplayBounds(id) == target, CGDisplayBounds(physicalID) == physicalFrame,
              CGMainDisplayID() == physicalID, CGDisplayIsInMirrorSet(id) == 0 else {
            throw ProbeError("实际拓扑与预期不符，退出实验并结束临时布局。")
        }
    }

    print("当前 offstage \(target)。接下来 \(seconds) 秒，请沿物理屏边缘和接触的角点移动鼠标或触控板。")
    fflush(stdout)
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(seconds)
    var last: CGPoint?
    var moves = 0
    var insideCount = 0
    var entries = 0
    var wasInside = false
    repeat {
        guard CGDisplayIsActive(id) != 0, CGDisplayBounds(id) == target,
              CGDisplayBounds(physicalID) == physicalFrame else {
            throw ProbeError("显示器布局已变化，本轮结果无效。")
        }
        if let point = CGEvent(source: nil)?.location {
            let inside = target.contains(point)
            if let last, last != point { moves += 1 }
            if inside {
                insideCount += 1
                if !wasInside { entries += 1 }
            }
            last = point
            wasInside = inside
        }
        Thread.sleep(forTimeInterval: 0.008)
    } while clock.now < deadline

    print("位置变化样本 \(moves)，在 offstage 内的样本 \(insideCount)，观测到进入 \(entries) 次。")
    if moves == 0 { throw ProbeError("没有采样到光标移动，本轮无效。") }
}

do {
    try MainActor.assumeIsolated { try checkPointerLayout() }
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
