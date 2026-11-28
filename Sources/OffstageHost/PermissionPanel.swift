import AppKit
import ApplicationServices
import DisplayBridge
import OffstageProtocol

@MainActor
private enum Permission: CaseIterable {
    case accessibility, screenRecording

    func title(in language: AppLanguage) -> String {
        switch self {
        case .accessibility: language.text("Accessibility", "辅助功能")
        case .screenRecording: language.text("Screen Recording", "屏幕录制")
        }
    }

    func purpose(in language: AppLanguage) -> String {
        switch self {
        case .accessibility: language.text("Move windows to the virtual display and back.", "把指定窗口搬入虚拟屏，再取回原位。")
        case .screenRecording: language.text("Capture, preview, and record the virtual display.", "截图、预览和录制虚拟屏的画面。")
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "macwindow"
        case .screenRecording: "record.circle"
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
        let granted: NSStackView
    }

    private let preferences: UserDefaults
    private let iconChanged: (MenuBarIcon) -> Void
    private let finished: (Bool) -> Void
    private let languageChanged: () -> Void
    private let later = NSButton()
    private let done = NSButton()
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let languagePicker = NSPopUpButton()
    private var rows: [Row] = []
    private var requested: Set<Permission> = []
    private var enablesDisplay = false
    private var positioned = false
    private var language: AppLanguage { .selected(in: preferences) }

    private func ui(_ english: String, _ chinese: String) -> String { language.text(english, chinese) }

    init(preferences: UserDefaults = .standard, iconChanged: @escaping (MenuBarIcon) -> Void,
         languageChanged: @escaping () -> Void = {},
         finished: @escaping (Bool) -> Void) {
        self.preferences = preferences
        self.iconChanged = iconChanged
        self.languageChanged = languageChanged
        self.finished = finished
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 568, height: 469),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init(window: panel)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        render(in: panel)
    }

    private func render(in panel: NSWindow) {
        panel.title = ui("Permissions & Appearance", "权限与外观")
        rows.removeAll()
        let body = column([
            makeHeader(),
            section(ui("System Permissions", "系统权限"), rows: Permission.allCases.map(makePermissionRow)),
            section(ui("Appearance", "外观"), rows: [makeIconRow(), makeLanguageRow()]),
        ], spacing: 20)

        hint.stringValue = ui("Return here after granting access. If macOS asks you to reopen offstage, follow its instructions.", "授权后请返回此窗口。如 macOS 要求重新打开 offstage，请按提示操作。")
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        later.title = ui("Later", "稍后")
        later.target = self
        later.action = #selector(close)
        later.keyEquivalent = "\u{1b}"
        done.target = self
        done.action = #selector(finishSetup)
        done.keyEquivalent = "\r"
        let footer = line([later, done], spacing: 8)

        let content = NSView()
        panel.contentView = content
        for view in [body, footer, hint] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: content.topAnchor, constant: 23),
            body.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            body.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            footer.topAnchor.constraint(greaterThanOrEqualTo: body.bottomAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22),
            hint.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: footer.leadingAnchor, constant: -16),
            hint.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
        ])
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    private func makeHeader() -> NSView {
        let appIcon = NSImageView(image: NSApplication.shared.applicationIconImage)
        appIcon.setAccessibilityElement(false)
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        NSLayoutConstraint.activate([
            appIcon.widthAnchor.constraint(equalToConstant: 62),
            appIcon.heightAnchor.constraint(equalToConstant: 62),
        ])
        let heading = NSTextField(labelWithString: "offstage")
        heading.font = .systemFont(ofSize: 26, weight: .semibold)
        let detail = description(ui("Give your Agent a virtual display.", "让 Agent 在独立的虚拟屏上工作。"), size: 13)
        return line([appIcon, column([heading, detail], spacing: 4)], spacing: 13)
    }

    private func makePermissionRow(_ permission: Permission) -> NSView {
        let name = NSTextField(labelWithString: permission.title(in: language))
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        let words = column([name, description(permission.purpose(in: language))], spacing: 4)
        let status = NSTextField(labelWithString: ui("Granted", "已授权"))
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: 12, weight: .medium)
        let check = symbol("checkmark.circle.fill", size: 13)
        check.contentTintColor = .systemGreen
        let granted = line([check, status], spacing: 5)
        let button = NSButton(title: ui("Grant Access…", "授予权限…"), target: self, action: #selector(authorize(_:)))
        button.tag = rows.count
        rows.append(Row(permission: permission, button: button, granted: granted))
        return line([symbol(permission.symbol), words, NSView(), granted, button], spacing: 11)
    }

    private func makeIconRow() -> NSView {
        let styles = MenuBarIcon.allCases
        let picker = NSSegmentedControl(labels: styles.map { $0.title(in: language) }, trackingMode: .selectOne,
                                        target: self, action: #selector(changeIcon(_:)))
        picker.segmentStyle = .rounded
        picker.setAccessibilityLabel(ui("Menu bar icon style", "菜单栏图标样式"))
        for (index, icon) in styles.enumerated() {
            picker.setImage(icon.image, forSegment: index)
            picker.setWidth(79, forSegment: index)
        }
        picker.selectedSegment = styles.firstIndex(of: MenuBarIcon.selected(in: preferences))!
        return line([symbol("menubar.rectangle"), description(ui("Menu Bar Icon", "菜单栏图标"), size: 13), NSView(), picker], spacing: 11)
    }

    private func makeLanguageRow() -> NSView {
        let label = ui("Language", "语言")
        let languages = AppLanguage.allCases
        languagePicker.removeAllItems()
        languagePicker.addItems(withTitles: languages.map { $0.title(in: language) })
        languagePicker.selectItem(at: languages.firstIndex(of: language)!)
        languagePicker.target = self
        languagePicker.action = #selector(changeLanguage)
        languagePicker.setAccessibilityLabel(label)
        return line([symbol("globe"), description(label, size: 13), NSView(), languagePicker], spacing: 11)
    }

    private func section(_ title: String, rows: [NSView]) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.contentViewMargins = .zero
        box.cornerRadius = 10
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        box.borderWidth = 1

        let items = NSStackView()
        items.orientation = .vertical
        items.alignment = .leading
        items.distribution = .fill
        items.spacing = 0
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let divider = NSBox()
                divider.boxType = .separator
                items.addArrangedSubview(divider)
                divider.widthAnchor.constraint(equalTo: items.widthAnchor).isActive = true
            }
            items.addArrangedSubview(row)
            NSLayoutConstraint.activate([
                row.widthAnchor.constraint(equalTo: items.widthAnchor),
                row.heightAnchor.constraint(equalToConstant: 57),
            ])
        }

        items.translatesAutoresizingMaskIntoConstraints = false
        let interior = box.contentView!
        interior.addSubview(items)
        NSLayoutConstraint.activate([
            items.leadingAnchor.constraint(equalTo: interior.leadingAnchor, constant: 13),
            items.trailingAnchor.constraint(equalTo: interior.trailingAnchor, constant: -13),
            items.centerYAnchor.constraint(equalTo: interior.centerYAnchor),
            box.heightAnchor.constraint(equalTo: items.heightAnchor, constant: 2),
        ])
        return column([label, box], spacing: 8)
    }

    private func description(_ text: String, size: CGFloat = 12) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func symbol(_ name: String, size: CGFloat = 16) -> NSImageView {
        let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
        let view = NSImageView(image: icon)
        view.symbolConfiguration = .init(pointSize: size, weight: .medium)
        view.contentTintColor = .secondaryLabelColor
        view.setAccessibilityElement(false)
        view.widthAnchor.constraint(equalToConstant: size + 4).isActive = true
        return view
    }

    private func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.spacing = spacing
        for view in views {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    private func line(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = spacing
        return stack
    }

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
            row.granted.isHidden = !granted
            row.button.isHidden = granted
            row.button.title = tried ? ui("Open System Settings…", "打开系统设置…") : ui("Grant Access…", "授予权限…")
            row.button.setAccessibilityLabel("\(row.permission.title(in: language)) \(row.button.title)")
        }
        hint.isHidden = permissions.allGranted
        later.isHidden = !enablesDisplay
        done.title = enablesDisplay ? ui("Enable offstage", "启用 offstage") : ui("Done", "完成")
        done.isEnabled = !enablesDisplay || permissions.allGranted
    }

    @objc private func changeIcon(_ picker: NSSegmentedControl) {
        let icon = MenuBarIcon.allCases[picker.selectedSegment]
        icon.save(in: preferences)
        iconChanged(icon)
    }

    @objc private func changeLanguage() {
        AppLanguage.allCases[languagePicker.indexOfSelectedItem].save(in: preferences)
        if let window {
            render(in: window)
            window.makeFirstResponder(languagePicker)
        }
        languageChanged()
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
