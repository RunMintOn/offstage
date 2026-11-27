import AppKit
import OffstageProtocol
import ServiceManagement

@MainActor
final class Menu: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let host: Host
    private let inactive: Bool
    private let openPermissionsOnLaunch: Bool
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var preview: MenuPreview?
    private let completedSetupKey = "completedPermissionSetup"
    private lazy var permissionPanel = PermissionPanel(iconChanged: { [weak self] icon in
        self?.item.button?.image = icon.image
    }, finished: { [weak self] enable in
        guard let self, enable else { return }
        UserDefaults.standard.set(true, forKey: completedSetupKey)
        startDisplay()
    })
    private var lastError: String?

    init(host: Host, inactive: Bool, openPermissions: Bool) {
        self.host = host
        self.inactive = inactive
        openPermissionsOnLaunch = openPermissions
        super.init()
        host.showPermissions = { [weak self] in self?.showPermissions() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let button = item.button {
            button.image = MenuBarIcon.selected().image
            button.toolTip = "offstage"
            button.setAccessibilityLabel("offstage")
            preview = MenuPreview(button: button, displays: host.displays)
        }
        item.menu = menu
        menu.delegate = self
        if openPermissionsOnLaunch || (!inactive && needsSetup) {
            showPermissions()
        } else if !inactive {
            startDisplay()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPermissions()
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let display = host.displays.info
        let visible = host.listedWindows()
        let handoffs = host.handoffs.statuses
        if let display {
            heading("虚拟屏 \(display.width)×\(display.height)")
            add("送出当前窗口", #selector(placeFocused))
            let placed = visible.filter { $0.displayID == display.id && host.windows.isManaged($0) }.map(\.id)
            let waiting = handoffs.filter { $0.state == .waiting }.map(\.window)
            let takeable = placed + waiting.filter { !placed.contains($0) }
            addWindows("取回窗口", items: takeable.map { id in
                (id, windowName(id, in: visible) + (waiting.contains(id) ? " · 等待取回" : ""))
            }, action: #selector(take(_:)))
            let taken = host.handoffs.takenWindows
            addWindows("继续 Agent 操作", items: taken.map { ($0.id, windowName($0.id, in: taken)) },
                       action: #selector(resume(_:)))
            if let recording = host.recordings.active {
                let seconds = Int(recording.duration.rounded(.down))
                switch recording.state {
                case .starting: heading("录屏正在开始…")
                case .recording: add(String(format: "停止录屏 · %d:%02d", seconds / 60, seconds % 60), #selector(stopRecording))
                case .finishing: heading("录屏正在保存…")
                case .saved, .interrupted: break
                }
            } else {
                add("开始录屏", #selector(startRecording))
            }
            add("停用并取回窗口", #selector(disable))
        } else {
            add("启用虚拟屏", #selector(enable))
        }
        let stuck = handoffs.filter { host.handoffs.operation(for: $0.window) != nil }
        addWindows("强制取回窗口…", items: stuck.map { ($0.window, windowName($0.window, in: visible)) },
                   action: #selector(recoverHandoff(_:)))
        addDisplayPosition(active: display)
        if !NSScreen.screensHaveSeparateSpaces { heading("请在系统设置开启「显示器具有单独的空间」") }

        if let lastError { heading(lastError) }
        menu.addItem(.separator())
        if let preview {
            add("悬浮预览", #selector(toggleFloatingPreview)).state = preview.isFloating ? .on : .off
        }
        if host.workbenchPortInUse { heading("工作台端口被占用，请重新打开工作台。") }
        add("打开工作台", #selector(openWorkbench))
        add("权限与外观…", #selector(showPermissions))
        if Bundle.main.bundleURL.pathExtension == "app" {
            let loginStatus = SMAppService.mainApp.status
            let entry = add("登录时启动", #selector(toggleLoginItem))
            if loginStatus == .enabled { entry.state = .on }
            if loginStatus == .requiresApproval {
                entry.state = .mixed
                add("打开登录项设置…", #selector(openLoginSettings))
            }
        }
        menu.addItem(.separator())
        add("退出 offstage", #selector(quit))
    }

    func menuWillOpen(_ menu: NSMenu) { preview?.setMenuOpen(true) }
    func menuDidClose(_ menu: NSMenu) { preview?.setMenuOpen(false) }
    func applicationDidChangeScreenParameters(_ notification: Notification) { preview?.screenParametersChanged() }

    @discardableResult
    private func add(_ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    private func windowName(_ id: UInt32, in windows: [WindowInfo]) -> String {
        guard let window = windows.first(where: { $0.id == id }) else { return "窗口 \(id)" }
        let title = window.title.flatMap { $0.isEmpty ? nil : $0 } ?? "窗口 \(id)"
        return window.app.isEmpty ? title : "\(window.app) · \(title)"
    }

    private func addWindows(_ title: String, items: [(UInt32, String)], action: Selector) {
        guard !items.isEmpty else { return }
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (id, name) in items {
            let entry = NSMenuItem(title: name, action: action, keyEquivalent: "")
            entry.target = self
            entry.representedObject = NSNumber(value: id)
            submenu.addItem(entry)
        }
        parent.submenu = submenu
        menu.addItem(parent)
    }

    private func addDisplayPosition(active display: DisplayInfo?) {
        let preferred = host.displays.preferredCorner
        let parent = NSMenuItem(title: "虚拟屏位置", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for corner in DisplayCorner.allCases {
            let entry = NSMenuItem(title: corner.title, action: #selector(selectDisplayCorner(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = corner.rawValue
            entry.state = corner == preferred ? .on : .off
            submenu.addItem(entry)
        }
        if let display {
            submenu.addItem(.separator())
            let current = host.displays.currentCorner(of: display)
            if current != preferred {
                let title = current.map { "当前位置 · \($0.title)" } ?? "当前位置由 macOS 排列决定"
                submenu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
            }
            submenu.addItem(NSMenuItem(title: "更改在下次启用时生效", action: nil, keyEquivalent: ""))
        }
        parent.submenu = submenu
        menu.addItem(parent)
    }

    @objc private func selectDisplayCorner(_ item: NSMenuItem) {
        guard let rawValue = item.representedObject as? String, let corner = DisplayCorner(rawValue: rawValue) else { return }
        host.displays.preferredCorner = corner
    }

    private func heading(_ title: String) {
        menu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
    }

    @discardableResult
    private func run(_ request: Request) async -> Bool {
        let reply = await host.handle(request)
        lastError = reply.error?.message
        return reply.ok
    }

    @objc private func placeFocused() {
        do {
            let window = try host.windows.focused()
            var request = Request(.place)
            request.window = window.id
            Task { await run(request) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func handoff(_ command: Request.Command, item: NSMenuItem) {
        var request = Request(command)
        request.window = (item.representedObject as? NSNumber)?.uint32Value
        Task { await run(request) }
    }

    @objc private func take(_ item: NSMenuItem) { handoff(.handoffTake, item: item) }
    @objc private func resume(_ item: NSMenuItem) { handoff(.handoffResume, item: item) }
    @objc private func recoverHandoff(_ item: NSMenuItem) {
        guard let id = (item.representedObject as? NSNumber)?.uint32Value,
              let token = host.handoffs.operation(for: id) else { return }
        let alert = NSAlert()
        alert.messageText = "强制取回「\(item.title)」？"
        alert.informativeText = "请先停止仍在操作这个窗口的 Agent。确认后，offstage 会结束该操作的登记并立即取回窗口。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "强制取回")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do {
            try host.recoverHandoff(id, token: token)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    @objc private func toggleFloatingPreview() { preview?.toggleFloating() }
    @objc private func enable() { Task { await run(Request(.enable)) } }
    @objc private func disable() { Task { await run(Request(.disable)) } }
    @objc private func startRecording() { Task { await run(Request(.recordStart)) } }
    @objc private func stopRecording() { Task { await run(Request(.recordStop)) } }
    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            } else {
                try service.register()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func openWorkbench() {
        Task {
            let reply = await host.handle(Request(.workbench))
            lastError = reply.error?.message
            if let url = reply.url { NSWorkspace.shared.open(url) }
        }
    }
    @objc private func quit() {
        Task { if await run(Request(.disable)) { NSApplication.shared.terminate(nil) } }
    }

    private var needsSetup: Bool {
        !UserDefaults.standard.bool(forKey: completedSetupKey) || !Permissions.current.allGranted
    }

    @objc private func showPermissions() {
        permissionPanel.show(enablesDisplay: !inactive && host.displays.info == nil && needsSetup)
    }

    private func startDisplay() {
        Task { await run(Request(.enable)) }
    }
}
