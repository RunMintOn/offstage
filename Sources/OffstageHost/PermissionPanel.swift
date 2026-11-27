import AppKit
import ApplicationServices
import DisplayBridge
import OffstageProtocol

@MainActor
private enum Permission: CaseIterable {
    case accessibility, screenRecording

    var title: String {
        switch self {
        case .accessibility: "辅助功能"
        case .screenRecording: "屏幕录制"
        }
    }

    var purpose: String {
        switch self {
        case .accessibility: "把指定窗口搬入虚拟屏，再取回原位。"
        case .screenRecording: "截图、预览和录制虚拟屏的画面。"
        }
    }

    var granted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .screenRecording: CGPreflightScreenCaptureAccess()
        }
    }

    func request() {
        switch self {
        case .accessibility:
            OffstageRequestAccessibility()
        case .screenRecording:
            _ = CGRequestScreenCaptureAccess()
        }
    }

    func openSettings() {
        let pane = self == .accessibility ? "Privacy_Accessibility" : "Privacy_ScreenCapture"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

extension Permissions {
    @MainActor static var current: Permissions {
        Permissions(accessibility: Permission.accessibility.granted, screenRecording: Permission.screenRecording.granted)
    }

    var allGranted: Bool { accessibility && screenRecording }
}

@MainActor
final class PermissionPanel: NSWindowController, NSWindowDelegate {
    private struct Row {
        let permission: Permission
        let button: NSButton
        let status: NSTextField
    }

    private let finished: (Bool) -> Void
    private let done = NSButton(title: "完成", target: nil, action: nil)
    private let hint = NSTextField(wrappingLabelWithString: "")
    private var rows: [Row] = []
    private var requested: Set<Permission> = []
    private var enablesDisplay = false
    private var positioned = false

    init(finished: @escaping (Bool) -> Void) {
        self.finished = finished
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 490, height: 316),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init(window: panel)
        panel.title = "offstage 权限"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self

        let heading = NSTextField(labelWithString: "授权后即可使用 offstage")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        let introduction = NSTextField(wrappingLabelWithString: "点击下面的按钮，按 macOS 提示为 offstage 开启权限。")
        introduction.textColor = .secondaryLabelColor

        let body = NSStackView(views: [heading, introduction])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 12
        body.translatesAutoresizingMaskIntoConstraints = false

        for permission in Permission.allCases {
            let line = NSBox()
            line.boxType = .separator
            body.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

            let name = NSTextField(labelWithString: permission.title)
            name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
            let detail = NSTextField(labelWithString: permission.purpose)
            detail.textColor = .secondaryLabelColor
            let words = NSStackView(views: [name, detail])
            words.orientation = .vertical
            words.alignment = .leading
            words.spacing = 3
            words.setHuggingPriority(.defaultLow, for: .horizontal)

            let status = NSTextField(labelWithString: "")
            status.textColor = .secondaryLabelColor
            let button = NSButton(title: "授予权限…", target: self, action: #selector(authorize(_:)))
            button.tag = rows.count
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 106).isActive = true
            let row = NSStackView(views: [words, status, button])
            row.spacing = 10
            row.alignment = .centerY
            body.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
            rows.append(Row(permission: permission, button: button, status: status))
        }

        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        body.addArrangedSubview(hint)
        hint.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true

        let later = NSButton(title: "稍后", target: self, action: #selector(close))
        done.target = self
        done.action = #selector(finishSetup)
        done.keyEquivalent = "\r"
        let footer = NSStackView(views: [later, done])
        footer.spacing = 8

        let content = panel.contentView!
        content.addSubview(body)
        content.addSubview(footer)
        footer.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            body.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            body.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            introduction.widthAnchor.constraint(equalTo: body.widthAnchor),
            footer.topAnchor.constraint(greaterThanOrEqualTo: body.bottomAnchor, constant: 12),
            footer.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func show(enablesDisplay: Bool) {
        self.enablesDisplay = enablesDisplay
        if !positioned {
            window?.center()
            positioned = true
        }
        refresh()
        window?.orderFrontRegardless()
        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { refresh() }

    private func refresh() {
        let permissions = Permissions.current
        for row in rows {
            let granted = row.permission == .accessibility ? permissions.accessibility : permissions.screenRecording
            let tried = requested.contains(row.permission)
            row.status.stringValue = granted ? "已授权" : "未授权"
            row.button.isEnabled = !granted
            row.button.title = granted ? "已允许" : (tried ? "打开系统设置…" : "授予权限…")
            row.button.setAccessibilityLabel("\(row.permission.title) \(row.button.title)")
        }
        hint.stringValue = permissions.allGranted
            ? "两项权限均已开启。"
            : "授权后回到这里。如果 macOS 提示「退出并重新打开」，请按提示操作。"
        done.title = enablesDisplay ? "启用 offstage" : "完成"
        done.isEnabled = permissions.allGranted
    }

    @objc private func authorize(_ button: NSButton) {
        let permission = rows[button.tag].permission
        if requested.insert(permission).inserted {
            permission.request()
        } else {
            permission.openSettings()
        }
        refresh()
    }

    @objc private func finishSetup() {
        close()
        finished(enablesDisplay)
    }
}
