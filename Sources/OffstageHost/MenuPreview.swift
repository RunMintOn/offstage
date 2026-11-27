import AppKit
import OffstageProtocol

@MainActor
final class MenuPreview: NSResponder {
    private let displays: Displays
    private weak var button: NSStatusBarButton?
    private var refresh: Task<Void, Never>?
    private let panel: NSPanel
    private let image: NSImageView
    private let message = NSTextField(labelWithString: "")

    init(button: NSStatusBarButton, displays: Displays) {
        self.button = button
        self.displays = displays
        let frame = NSRect(x: 0, y: 0, width: 320, height: 180)
        image = NSImageView(frame: frame)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        super.init()
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.hasShadow = true

        let content = NSView(frame: frame)
        panel.contentView = content
        image.imageScaling = .scaleProportionallyUpOrDown
        content.addSubview(image)
        message.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
        button.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                              owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) {
        hide()
        refresh = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let button, let window = button.window, let screen = window.screen,
                  displays.info != nil else { return }
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            let x = min(max(anchor.midX - panel.frame.width / 2, screen.visibleFrame.minX),
                        screen.visibleFrame.maxX - panel.frame.width)
            panel.setFrameOrigin(NSPoint(x: x, y: anchor.minY - panel.frame.height - 5))
            update(message: "正在读取虚拟屏…")
            panel.orderFrontRegardless()
            while !Task.isCancelled {
                guard let display = displays.info else {
                    hide()
                    return
                }
                guard Permissions.current.screenRecording else {
                    update(message: "请先开启屏幕录制权限。")
                    return
                }
                do {
                    let frame = try await Capture.image(display: display, maxWidth: 640)
                    guard !Task.isCancelled else { return }
                    if displays.info?.id == display.id {
                        image.image = NSImage(cgImage: frame, size: .zero)
                        message.isHidden = true
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    update(message: "现在无法读取虚拟屏。")
                }
                try? await Task.sleep(for: .milliseconds(650))
            }
        }
    }

    override func mouseExited(with event: NSEvent) { hide() }

    func hide() {
        refresh?.cancel()
        refresh = nil
        panel.orderOut(nil)
        image.image = nil
    }

    private func update(message text: String) {
        image.image = nil
        message.stringValue = text
        message.isHidden = false
    }
}
