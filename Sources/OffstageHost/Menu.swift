import AppKit
import OffstageProtocol

@MainActor
final class Menu: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let host: Host
    private let inactive: Bool
    private let openPermissionsOnLaunch: Bool
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let completedSetupKey = "completedPermissionSetup"
    private lazy var permissionPanel = PermissionPanel { [weak self] enable in
        guard let self, enable else { return }
        UserDefaults.standard.set(true, forKey: completedSetupKey)
        startDisplay()
    }
    private var lastError: String?

    init(host: Host, inactive: Bool, openPermissions: Bool) {
        self.host = host
        self.inactive = inactive
        openPermissionsOnLaunch = openPermissions
        super.init()
        host.showPermissions = { [weak self] in self?.showPermissions() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "offstage"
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
        if let display = host.displays.info {
            heading("虚拟屏 \(display.width)×\(display.height)")
            add("送出当前窗口", #selector(placeFocused))
            let placed = host.windows.list().filter { $0.displayID == display.id }
            if !placed.isEmpty {
                let parent = NSMenuItem(title: "取回窗口", action: nil, keyEquivalent: "")
                let submenu = NSMenu()
                for window in placed {
                    let child = NSMenuItem(title: window.title ?? "\(window.app) · \(window.id)",
                                           action: #selector(release(_:)), keyEquivalent: "")
                    child.target = self
                    child.representedObject = NSNumber(value: window.id)
                    submenu.addItem(child)
                }
                parent.submenu = submenu
                menu.addItem(parent)
            }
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

        if let lastError { heading(lastError) }
        menu.addItem(.separator())
        add("打开工作台", #selector(openWorkbench))
        add(Permissions.current.allGranted ? "权限设置…" : "授予权限…", #selector(showPermissions))
        menu.addItem(.separator())
        add("退出 offstage", #selector(quit))
    }

    private func add(_ title: String, _ action: Selector) {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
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

    @objc private func release(_ item: NSMenuItem) {
        var request = Request(.release)
        request.window = (item.representedObject as? NSNumber)?.uint32Value
        Task { await run(request) }
    }

    @objc private func enable() { Task { await run(Request(.enable)) } }
    @objc private func disable() { Task { await run(Request(.disable)) } }
    @objc private func startRecording() { Task { await run(Request(.recordStart)) } }
    @objc private func stopRecording() { Task { await run(Request(.recordStop)) } }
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
        Task {
            let restored = await host.handle(Request(.disable))
            if restored.ok { await run(Request(.enable)) }
            else { lastError = restored.error?.message }
        }
    }
}
