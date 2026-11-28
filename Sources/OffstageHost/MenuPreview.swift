import AppKit
import OffstageProtocol

@MainActor
final class MenuPreview: NSResponder, NSWindowDelegate {
    private let displays: Displays
    private let defaults: UserDefaults
    private weak var button: NSStatusBarButton?
    private let hover = PreviewPanel(width: 320, floating: false)
    private let floating = PreviewPanel(width: 384, floating: true)
    private var refresh: Task<Void, Never>?
    private var hoverDelay: Task<Void, Never>?
    private var menuOpen = false
    private let originKey = "floatingPreviewOrigin"

    var isFloating: Bool { floating.isVisible }

    init(button: NSStatusBarButton, displays: Displays, defaults: UserDefaults = .standard) {
        self.button = button
        self.displays = displays
        self.defaults = defaults
        super.init()
        floating.delegate = self
        button.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                              owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) {
        guard !menuOpen, !isFloating, displays.info != nil else { return }
        hoverDelay?.cancel()
        hoverDelay = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, let anchor = menuAnchor(), let screen = button?.window?.screen else { return }
            position(hover, at: below(anchor, panel: hover), in: screen.visibleFrame)
            show(hover)
        }
    }

    override func mouseExited(with event: NSEvent) { hideHover() }

    func setMenuOpen(_ open: Bool) {
        menuOpen = open
        if open { hideHover() }
    }

    func toggleFloating() {
        if isFloating {
            floating.performClose(nil)
        } else {
            hideHover()
            let saved = defaults.string(forKey: originKey).map(NSPointFromString)
            placeFloating(at: saved ?? menuAnchor().map { below($0, panel: floating) })
            show(floating)
        }
    }

    func screenParametersChanged() {
        if isFloating { placeFloating(at: floating.frame.origin) }
    }

    func updateLanguage() {
        hover.updateLanguage()
        floating.updateLanguage()
    }

    func windowDidMove(_ notification: Notification) {
        defaults.set(NSStringFromPoint(floating.frame.origin), forKey: originKey)
    }

    func windowWillClose(_ notification: Notification) { stopRefresh(floating) }

    private func hideHover() {
        hoverDelay?.cancel()
        hoverDelay = nil
        guard hover.isVisible else { return }
        hover.orderOut(nil)
        stopRefresh(hover)
    }

    private func show(_ panel: PreviewPanel) {
        panel.showMessage(ui("Loading the virtual display…", "正在读取虚拟屏…"))
        panel.orderFrontRegardless()
        refresh?.cancel()
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let display = displays.info {
                    do {
                        let frame = try await Capture.image(display: display, maxWidth: 640)
                        guard !Task.isCancelled else { return }
                        if displays.info?.id == display.id { panel.showImage(frame) }
                    } catch {
                        guard !Task.isCancelled else { return }
                        panel.showMessage(Permissions.current.screenRecording
                                          ? ui("Could not read the virtual display.", "现在无法读取虚拟屏。") : ui("Grant Screen Recording access first.", "请先开启屏幕录制权限。"))
                    }
                } else if panel === hover {
                    hideHover()
                    return
                } else {
                    panel.showMessage(ui("The virtual display is off", "虚拟屏未启用"))
                }
                try? await Task.sleep(for: .milliseconds(650))
            }
        }
    }

    private func stopRefresh(_ panel: PreviewPanel) {
        refresh?.cancel()
        refresh = nil
        panel.showMessage("")
    }

    private func menuAnchor() -> NSRect? {
        guard let button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func below(_ anchor: NSRect, panel: NSPanel) -> NSPoint {
        NSPoint(x: anchor.midX - panel.frame.width / 2, y: anchor.minY - panel.frame.height - 5)
    }

    private func placeFloating(at origin: NSPoint?) {
        let physical = NSScreen.screens.filter {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value != displays.id
        }
        let screen = origin.flatMap { point in
            // Use the title bar to identify the display when the panel straddles a boundary.
            let titleBar = NSPoint(x: point.x + floating.frame.width / 2, y: point.y + floating.frame.height - 10)
            return physical.first { $0.frame.contains(titleBar) }
        } ?? physical.first(where: { $0 == button?.window?.screen }) ?? physical.first
        guard let screen else { return }
        let area = screen.visibleFrame
        let fallback = NSPoint(x: area.maxX - floating.frame.width - 16, y: area.maxY - floating.frame.height - 16)
        position(floating, at: origin ?? fallback, in: area)
    }

    private func position(_ panel: NSPanel, at origin: NSPoint, in area: NSRect) {
        let x = max(area.minX, min(origin.x, area.maxX - panel.frame.width))
        let y = max(area.minY, min(origin.y, area.maxY - panel.frame.height))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

@MainActor
private final class PreviewPanel: NSPanel {
    private let image = NSImageView()
    private let message = NSTextField(labelWithString: "")

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(width: CGFloat, floating: Bool) {
        let frame = NSRect(x: 0, y: 0, width: width, height: width * 9 / 16)
        super.init(contentRect: frame,
                   styleMask: floating ? [.titled, .closable, .nonactivatingPanel] : [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        updateLanguage()
        isReleasedWhenClosed = false
        level = floating ? .floating : .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = !floating
        isMovableByWindowBackground = floating
        hidesOnDeactivate = false
        hasShadow = true

        let content = NSView(frame: frame)
        contentView = content
        image.frame = content.bounds
        image.autoresizingMask = [.width, .height]
        image.imageScaling = .scaleProportionallyUpOrDown
        content.addSubview(image)
        message.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
    }

    func updateLanguage() {
        title = ui("offstage Floating Preview", "offstage 悬浮预览")
        image.setAccessibilityLabel(ui("Live virtual display preview", "虚拟屏实时画面"))
    }

    func showMessage(_ text: String) {
        image.image = nil
        message.stringValue = text
        message.isHidden = text.isEmpty
    }

    func showImage(_ frame: CGImage) {
        image.image = NSImage(cgImage: frame, size: .zero)
        message.isHidden = true
    }
}
