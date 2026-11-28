import AppKit
import ApplicationServices
import DisplayBridge
import OffstageProtocol

@MainActor
final class Windows {
    private struct Original: Codable {
        let id: UInt32
        let pid: Int32
        let frame: CGRect
        let display: UInt32?
    }

    private let journal = LocalControl.directory.appending(path: "windows.json")
    private var originals: [UInt32: Original] = [:]

    init() {
        if let data = try? Data(contentsOf: journal),
           let originals = try? JSONDecoder().decode([UInt32: Original].self, from: data) {
            self.originals = originals
        }
    }

    var hasManagedWindows: Bool { !originals.isEmpty }

    func list() -> [WindowInfo] {
        let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                            kCGNullWindowID) as? [[String: Any]] ?? []
        return raw.compactMap {
            guard ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let pid = ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let bounds = $0[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), !frame.isEmpty else { return nil }
            let owner = NSRunningApplication(processIdentifier: pid)
            return WindowInfo(id: id, pid: pid, app: owner?.localizedName ?? $0[kCGWindowOwnerName as String] as? String ?? "",
                              bundleID: owner?.bundleIdentifier, title: $0[kCGWindowName as String] as? String,
                              frame: frame, displayID: Displays.containing(frame))
        }
    }

    func matching(_ app: String) -> [WindowInfo] {
        list().filter {
            $0.app.compare(app, options: .caseInsensitive) == .orderedSame
                || $0.bundleID?.compare(app, options: .caseInsensitive) == .orderedSame
                || String($0.pid) == app
        }
    }

    func isManaged(_ window: WindowInfo) -> Bool { originals[window.id]?.pid == window.pid }

    func exists(_ window: WindowInfo) -> Bool {
        guard NSRunningApplication(processIdentifier: window.pid) != nil else { return false }
        // A minimized window is absent from the on-screen list but stays in AX.
        do { return try findElement(id: window.id, pid: window.pid) != nil }
        catch { return true }
    }

    func checkOperationTarget(_ id: UInt32, on display: DisplayInfo) throws -> WindowInfo {
        guard let window = list().first(where: { $0.id == id }) else {
            throw OffstageError("window_missing", "Window \(id) has closed or is no longer visible.", "目标窗口 \(id) 已关闭或不可见。")
        }
        guard isManaged(window) else {
            throw OffstageError("window_unmanaged", "Use offstage to move window \(id) to the virtual display first.", "请先用 offstage 将目标窗口 \(id) 搬入虚拟屏。")
        }
        let element = try element(id: id, pid: window.pid)
        let current = try frame(of: element)
        guard display.frame.insetBy(dx: -1, dy: -1).contains(current) else {
            throw OffstageError("window_outside_display", "Window \(id) has left the virtual display.", "目标窗口 \(id) 已离开虚拟屏。")
        }
        let children = copy(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        let hasSheet = children.contains { copy($0, kAXRoleAttribute) as? String == kAXSheetRole }
        let focused = copy(AXUIElementCreateApplication(window.pid), kAXFocusedWindowAttribute)
        var hasModal = false
        if let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() {
            let dialog = focused as! AXUIElement
            hasModal = copy(dialog, kAXModalAttribute) as? Bool == true
                || copy(dialog, kAXRoleAttribute) as? String == kAXSheetRole
        }
        guard !hasSheet, !hasModal else {
            throw OffstageError("window_blocked", "The app has a blocking dialog or sheet. Ask the user to take over.", "应用有阻塞的弹窗或工作表，请由用户接手处理。")
        }
        return windowInfo(window, frame: current, display: display.id, element: element)
    }

    func focused() throws -> WindowInfo {
        try requireAccessibility()
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let value = copy(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID(),
              let window = list().first(where: { $0.id == OffstageWindowID(value as! AXUIElement) }) else {
            throw OffstageError("window_missing", "There is no focused window to send.", "没有可送出的当前窗口。")
        }
        return window
    }

    func place(_ window: WindowInfo, on display: DisplayInfo) throws -> WindowInfo {
        let element = try element(id: window.id, pid: window.pid)
        let current = try frame(of: element)
        if display.frame.contains(current) {
            guard isManaged(window) else {
                throw OffstageError("window_unmanaged", "Window \(window.id) is already on the virtual display and has no saved position to return to.", "窗口 \(window.id) 已在虚拟屏上，缺少可用于取回的原位置。")
            }
            return windowInfo(window, frame: current, display: display.id, element: element)
        }
        if originals[window.id]?.pid != window.pid {
            originals[window.id] = Original(id: window.id, pid: window.pid, frame: current, display: window.displayID)
            try persist()
        }

        let target = fitted(current, into: display.frame)
        do {
            try move(element, from: current, to: target)
            let actual = try frame(of: element)
            guard display.frame.insetBy(dx: -1, dy: -1).contains(actual) else {
                throw OffstageError("window_not_moved", "Window \(window.id) in \(window.app) did not move fully onto the virtual display.", "\(window.app) 的窗口 \(window.id) 未完全进入虚拟屏。")
            }
            return windowInfo(window, frame: actual, display: display.id, element: element)
        } catch {
            if let changed = try? frame(of: element), changed != current {
                try? move(element, from: changed, to: current)
            }
            if (try? frame(of: element)) == current {
                originals.removeValue(forKey: window.id)
                try persist()
            }
            throw error
        }
    }

    func release(_ id: UInt32, avoiding virtualID: UInt32?) throws -> WindowInfo? {
        guard let original = originals[id] else {
            throw OffstageError("window_unmanaged", "Window \(id) has no saved position to return to.", "窗口 \(id) 没有可取回的原位置。")
        }
        try requireAccessibility()
        guard let running = NSRunningApplication(processIdentifier: original.pid), !running.isTerminated else {
            try forget(id)
            return nil
        }
        guard let element = try findElement(id: id, pid: original.pid) else {
            if let descriptions = CGWindowListCreateDescriptionFromArray([NSNumber(value: id)] as CFArray)
                as? [[String: Any]],
               descriptions.contains(where: { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == original.pid }) {
                throw OffstageError("window_unavailable", "Window \(id) is still open but is currently unavailable to the app's accessibility interface.", "窗口 \(id) 仍打开，暂时不在应用可操作的窗口列表中。")
            }
            try forget(id)
            return nil
        }

        let current = try frame(of: element)
        let physical = Displays.ids().filter { $0 != virtualID && CGDisplayIsActive($0) != 0 }
        let home = original.display.flatMap { physical.contains($0) ? $0 : nil }
        guard let targetID = home ?? physical.first(where: { CGDisplayIsMain($0) != 0 }) ?? physical.first else {
            throw OffstageError("physical_display_missing", "There is no physical display to return the window to.", "没有可用于取回窗口的物理屏。")
        }
        let available = CGDisplayBounds(targetID)
        let target: CGRect
        if home != nil, available.contains(original.frame) {
            target = original.frame
        } else {
            target = fitted(original.frame, into: available)
        }
        try move(element, from: current, to: target)
        let actual = try frame(of: element)
        guard Displays.containing(actual) == targetID else {
            throw OffstageError("window_not_restored", "Window \(id) did not return to a physical display.", "窗口 \(id) 未回到物理屏。")
        }
        try forget(id)
        let window = WindowInfo(id: id, pid: original.pid, app: running.localizedName ?? "",
                                bundleID: running.bundleIdentifier, title: nil, frame: actual, displayID: targetID)
        return windowInfo(window, frame: actual, display: targetID, element: element)
    }

    func restoreAll(avoiding virtualID: UInt32?) throws -> [WindowInfo] {
        var restored: [WindowInfo] = []
        var firstError: (any Error)?
        for id in originals.keys.sorted() {
            do {
                if let window = try release(id, avoiding: virtualID) { restored.append(window) }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
        return restored
    }

    private func forget(_ id: UInt32) throws {
        originals.removeValue(forKey: id)
        try persist()
    }

    private func persist() throws {
        try JSONEncoder().encode(originals).write(to: journal, options: .atomic)
    }

    private func requireAccessibility() throws {
        guard AXIsProcessTrusted() else {
            throw OffstageError("accessibility_required", "Grant offstage Accessibility access in System Settings.", "请在系统设置中授予 offstage 辅助功能权限。")
        }
    }

    private func element(id: UInt32, pid: Int32) throws -> AXUIElement {
        try requireAccessibility()
        guard let element = try findElement(id: id, pid: pid) else {
            throw OffstageError("window_unavailable", "The app does not expose window \(id) for moving.", "应用没有可搬运的窗口 \(id)。")
        }
        return element
    }

    private func findElement(id: UInt32, pid: Int32) throws -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 2)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
        if result == .noValue { return nil }
        guard result == .success, let windows = value as? [AXUIElement] else {
            throw OffstageError("window_lookup", "Could not read the windows of process \(pid) (\(result.rawValue)).", "无法读取应用 \(pid) 的窗口（\(result.rawValue)）。")
        }
        return windows.first { OffstageWindowID($0) == id }
    }

    private func windowInfo(_ window: WindowInfo, frame: CGRect, display: UInt32, element: AXUIElement) -> WindowInfo {
        WindowInfo(id: window.id, pid: window.pid, app: window.app, bundleID: window.bundleID,
                   title: copy(element, kAXTitleAttribute) as? String ?? window.title,
                   frame: frame, displayID: display)
    }

    private func fitted(_ frame: CGRect, into display: CGRect) -> CGRect {
        let size = CGSize(width: min(frame.width, display.width), height: min(frame.height, display.height))
        return CGRect(x: display.midX - size.width / 2, y: display.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    private func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private func frame(of element: AXUIElement) throws -> CGRect {
        var position = CGPoint.zero
        var size = CGSize.zero
        guard let point = copy(element, kAXPositionAttribute), CFGetTypeID(point) == AXValueGetTypeID(),
              let dimensions = copy(element, kAXSizeAttribute), CFGetTypeID(dimensions) == AXValueGetTypeID(),
              AXValueGetValue(point as! AXValue, .cgPoint, &position),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else {
            throw OffstageError("window_frame", "The app did not provide a readable window position or size.", "应用没有提供可读的窗口位置或尺寸。")
        }
        return CGRect(origin: position, size: size)
    }

    private func move(_ element: AXUIElement, from: CGRect, to: CGRect) throws {
        var position = to.origin
        var size = to.size
        if from.size != size, let value = AXValueCreate(.cgSize, &size),
           AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value) != .success {
            throw OffstageError("window_size", "The app refused to resize the window.", "应用拒绝调整窗口尺寸。")
        }
        if from.origin != position, let value = AXValueCreate(.cgPoint, &position),
           AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) != .success {
            throw OffstageError("window_position", "The app refused to move the window.", "应用拒绝调整窗口位置。")
        }
    }
}
