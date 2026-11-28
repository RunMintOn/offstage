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
    }, languageChanged: { [weak self] in
        self?.preview?.updateLanguage()
    }, finished: { [weak self] enable in
        guard let self, enable else { return }
        UserDefaults.standard.set(true, forKey: completedSetupKey)
        startDisplay()
    })
    private var lastError: (any Error)?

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
            heading(ui("Virtual display \(display.width)×\(display.height)", "虚拟屏 \(display.width)×\(display.height)"))
            add(ui("Send Front Window", "送出当前窗口"), #selector(placeFocused))
            let placed = visible.filter { $0.displayID == display.id && host.windows.isManaged($0) }.map(\.id)
            let waiting = handoffs.filter { $0.state == .waiting }.map(\.window)
            let takeable = placed + waiting.filter { !placed.contains($0) }
            addWindows(ui("Return Window", "取回窗口"), items: takeable.map { id in
                (id, windowName(id, in: visible) + (waiting.contains(id) ? ui(" · Waiting to return", " · 等待取回") : ""))
            }, action: #selector(take(_:)))
            let taken = host.handoffs.takenWindows
            addWindows(ui("Resume Agent Work", "继续 Agent 操作"), items: taken.map { ($0.id, windowName($0.id, in: taken)) },
                       action: #selector(resume(_:)))
            if let recording = host.recordings.active {
                let seconds = Int(recording.duration.rounded(.down))
                switch recording.state {
                case .starting: heading(ui("Starting recording…", "录屏正在开始…"))
                case .recording: add(String(format: ui("Stop Recording · %d:%02d", "停止录屏 · %d:%02d"), seconds / 60, seconds % 60), #selector(stopRecording))
                case .finishing: heading(ui("Saving recording…", "录屏正在保存…"))
                case .saved, .interrupted: break
                }
            } else {
                add(ui("Start Recording", "开始录屏"), #selector(startRecording))
            }
            add(ui("Disable and Return Windows", "停用并取回窗口"), #selector(disable))
        } else {
            add(ui("Enable Virtual Display", "启用虚拟屏"), #selector(enable))
        }
        let stuck = handoffs.filter { host.handoffs.operation(for: $0.window) != nil }
        addWindows(ui("Force Return Window…", "强制取回窗口…"), items: stuck.map { ($0.window, windowName($0.window, in: visible)) },
                   action: #selector(recoverHandoff(_:)))
        addDisplayPosition(active: display)
        if !NSScreen.screensHaveSeparateSpaces { heading(ui("Turn on “Displays have separate Spaces” in System Settings", "请在系统设置开启「显示器具有单独的空间」")) }

        if let lastError { heading(uiMessage(lastError)) }
        menu.addItem(.separator())
        if let preview {
            add(ui("Floating Preview", "悬浮预览"), #selector(toggleFloatingPreview)).state = preview.isFloating ? .on : .off
        }
        if host.workbenchPortInUse { heading(ui("Workbench port is in use. Reopen the workbench.", "工作台端口被占用，请重新打开工作台。")) }
        add(ui("Open Workbench", "打开工作台"), #selector(openWorkbench))
        add(ui("Permissions & Appearance…", "权限与外观…"), #selector(showPermissions))
        if Bundle.main.bundleURL.pathExtension == "app" {
            let loginStatus = SMAppService.mainApp.status
            let entry = add(ui("Launch at Login", "登录时启动"), #selector(toggleLoginItem))
            if loginStatus == .enabled { entry.state = .on }
            if loginStatus == .requiresApproval {
                entry.state = .mixed
                add(ui("Open Login Items Settings…", "打开登录项设置…"), #selector(openLoginSettings))
            }
        }
        menu.addItem(.separator())
        add(ui("Quit offstage", "退出 offstage"), #selector(quit))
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
        guard let window = windows.first(where: { $0.id == id }) else { return ui("Window \(id)", "窗口 \(id)") }
        let title = window.title.flatMap { $0.isEmpty ? nil : $0 } ?? ui("Window \(id)", "窗口 \(id)")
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
        let parent = NSMenuItem(title: ui("Virtual Display Position", "虚拟屏位置"), action: nil, keyEquivalent: "")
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
                let title = current.map { ui("Current position · \($0.title)", "当前位置 · \($0.title)") } ?? ui("Current position set by macOS", "当前位置由 macOS 排列决定")
                submenu.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
            }
            submenu.addItem(NSMenuItem(title: ui("Applies the next time you enable the display", "更改在下次启用时生效"), action: nil, keyEquivalent: ""))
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
        lastError = reply.error
        return reply.ok
    }

    @objc private func placeFocused() {
        do {
            let window = try host.windows.focused()
            var request = Request(.place)
            request.window = window.id
            Task { await run(request) }
        } catch {
            lastError = error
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
        alert.messageText = ui("Force return “\(item.title)”?", "强制取回「\(item.title)」？")
        alert.informativeText = ui("Stop the Agent working in this window first. Confirm to clear that operation and return the window immediately.", "请先停止仍在操作这个窗口的 Agent。确认后，offstage 会结束该操作的登记并立即取回窗口。")
        alert.addButton(withTitle: ui("Cancel", "取消"))
        alert.addButton(withTitle: ui("Force Return", "强制取回"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do {
            try host.recoverHandoff(id, token: token)
            lastError = nil
        } catch {
            lastError = error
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
            lastError = error
        }
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func openWorkbench() {
        Task {
            let reply = await host.handle(Request(.workbench))
            lastError = reply.error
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
