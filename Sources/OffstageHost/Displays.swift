import CoreGraphics
import DisplayBridge
import Foundation
import OffstageProtocol

@MainActor
final class Displays {
    private let cornerKey = "virtualDisplayCorner"
    private var owned: OffstageVirtualDisplay?
    private var lastAttempt: Date?
    private(set) var creating = false

    var id: CGDirectDisplayID? { owned?.displayID }

    var preferredCorner: DisplayCorner {
        get { UserDefaults.standard.string(forKey: cornerKey).flatMap(DisplayCorner.init(rawValue:)) ?? .topLeft }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: cornerKey) }
    }

    var info: DisplayInfo? {
        creating ? nil : onlineInfo
    }

    private var onlineInfo: DisplayInfo? {
        guard let id, CGDisplayIsActive(id) != 0,
              CGDisplayIsInMirrorSet(id) == 0 else { return nil }
        return Self.info(id)
    }

    func currentCorner(of display: DisplayInfo) -> DisplayCorner? {
        let frames = Self.activeFrames(excluding: display.id)
        return DisplayCorner.allCases.first {
            $0.origin(for: display.frame.size, beside: frames) == display.frame.origin
        }
    }

    func enable() async throws -> DisplayInfo {
        if let info { return info }
        try checkCooldown()
        creating = true
        defer { creating = false }
        lastAttempt = Date()

        let before = Self.topology()
        let frames = Self.activeFrames()
        let corner = preferredCorner
        guard let display = OffstageVirtualDisplay(name: "offstage") else {
            throw OffstageError("display_unavailable", "macOS could not create the offstage virtual display.", "macOS 未能建立 offstage 虚拟显示器。")
        }
        owned = display
        let id = display.displayID
        do {
            // WindowServer publishes the new display asynchronously.
            try await Task.sleep(for: .milliseconds(200))
            try assertExtended(id, before: before)
            let frame = CGDisplayBounds(id)
            if let origin = corner.origin(for: frame.size, beside: frames), frame.origin != origin {
                var config: CGDisplayConfigRef?
                guard CGBeginDisplayConfiguration(&config) == .success, let config else {
                    throw OffstageError("display_origin", "Could not begin positioning the virtual display.", "无法开始设置虚拟屏位置。")
                }
                guard CGConfigureDisplayOrigin(config, id, Int32(origin.x), Int32(origin.y)) == .success else {
                    CGCancelDisplayConfiguration(config)
                    throw OffstageError("display_origin", "Could not set the virtual display position.", "无法设置虚拟屏位置。")
                }
                guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
                    throw OffstageError("display_origin", "macOS rejected the virtual display position.", "系统未接受虚拟屏位置。")
                }
            }
            try assertExtended(id, before: before)
            return Self.info(id)
        } catch {
            owned = nil
            throw error
        }
    }

    func checkCooldown() throws {
        if creating || (lastAttempt.map { Date().timeIntervalSince($0) < 5 } ?? false) {
            throw OffstageError("display_busy", "The virtual display is starting or was created less than five seconds ago.", "虚拟屏正在建立，或距离上次建屏还不到 5 秒。")
        }
    }

    func disable() throws {
        guard !creating else { throw OffstageError("display_busy", "The virtual display is starting.", "虚拟屏正在建立。") }
        owned = nil
    }

    private func assertExtended(_ id: CGDirectDisplayID, before: [CGDirectDisplayID: Topology]) throws {
        guard onlineInfo != nil, Self.topology().filter({ $0.key != id }) == before else {
            throw OffstageError("display_topology", "The virtual display could not join in extended mode, or the physical display layout changed.", "虚拟屏未能以扩展模式加入，或物理屏布局发生变化。")
        }
    }

    static func ids() -> [CGDirectDisplayID] {
        let maximum: UInt32 = 64
        var values = [CGDirectDisplayID](repeating: 0, count: Int(maximum))
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(maximum, &values, &count) == .success else { return [] }
        return Array(values.prefix(Int(count)))
    }

    static func info(_ id: CGDirectDisplayID) -> DisplayInfo {
        DisplayInfo(id: id, frame: CGDisplayBounds(id), width: CGDisplayPixelsWide(id), height: CGDisplayPixelsHigh(id))
    }

    private static func activeFrames(excluding excluded: CGDirectDisplayID? = nil) -> [CGRect] {
        ids().filter { $0 != excluded && CGDisplayIsActive($0) != 0 }.map(CGDisplayBounds)
    }

    private struct Topology: Equatable {
        let bounds: CGRect
        let pixels: CGSize
        let mirrors: CGDirectDisplayID
        let main: Bool
    }

    private static func topology() -> [CGDirectDisplayID: Topology] {
        Dictionary(uniqueKeysWithValues: ids().map { id in
            (id, Topology(bounds: CGDisplayBounds(id),
                          pixels: CGSize(width: CGDisplayPixelsWide(id), height: CGDisplayPixelsHigh(id)),
                          mirrors: CGDisplayMirrorsDisplay(id), main: CGDisplayIsMain(id) != 0))
        })
    }

    static func containing(_ frame: CGRect) -> CGDirectDisplayID? {
        let overlaps = ids().compactMap { id -> (CGDirectDisplayID, CGFloat)? in
            guard CGDisplayIsActive(id) != 0 else { return nil }
            let intersection = frame.intersection(CGDisplayBounds(id))
            guard !intersection.isNull, !intersection.isEmpty else { return nil }
            return (id, intersection.width * intersection.height)
        }
        return overlaps.max(by: { $0.1 < $1.1 })?.0
    }
}
