import AppKit
import Darwin

@main
@MainActor
struct Fixture {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let primary = makeWindow("offstage fixture · PRIMARY", color: .systemBlue, offset: 0)
        let secondary = makeWindow("offstage fixture · SECONDARY", color: .systemOrange, offset: 130)
        primary.orderFrontRegardless()
        secondary.orderFrontRegardless()
        signal(SIGUSR1, SIG_IGN)
        let change = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        change.setEventHandler {
            primary.contentView?.layer?.backgroundColor = NSColor.systemGreen.cgColor
        }
        change.resume()
        signal(SIGUSR2, SIG_IGN)
        let toggleSheet = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)
        toggleSheet.setEventHandler {
            if let sheet = primary.attachedSheet {
                primary.endSheet(sheet)
                sheet.orderOut(nil)
            } else {
                let alert = NSAlert()
                alert.messageText = "offstage fixture · BLOCKING SHEET"
                alert.beginSheetModal(for: primary)
            }
        }
        toggleSheet.resume()
        withExtendedLifetime((primary, secondary, change, toggleSheet)) { app.run() }
    }

    private static func makeWindow(_ title: String, color: NSColor, offset: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 80 + offset, y: 100 + offset, width: 420, height: 260),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.title = title
        let view = NSView(frame: .zero)
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
        let label = NSTextField(labelWithString: title)
        label.textColor = .white
        label.font = .boldSystemFont(ofSize: 22)
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        window.contentView = view
        return window
    }
}
