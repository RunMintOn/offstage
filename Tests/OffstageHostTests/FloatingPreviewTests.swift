import AppKit
import Testing
@testable import OffstageHost

@MainActor
struct FloatingPreviewTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OFFSTAGE_TEST_FLOATING_PREVIEW"] == "1"))
    func previewCanCloseAndReopenWithoutTakingKeyWindow() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let screen = try #require(NSScreen.main)
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(status) }
        let button = try #require(status.button)
        let suite = "offstage.preview-tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preview = MenuPreview(button: button, displays: Displays(), defaults: defaults)
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier

        preview.toggleFloating()
        let window = try #require(app.windows.first { $0.isVisible && $0.title == "offstage 悬浮预览" })
        defer { if preview.isFloating { preview.toggleFloating() } }
        #expect(window.styleMask.contains(.nonactivatingPanel))
        #expect(window.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(!window.canBecomeKey)
        #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmost)

        let area = screen.visibleFrame
        let origin = NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2)
        window.setFrameOrigin(origin)
        let movedOrigin = window.frame.origin
        let close = try #require(window.standardWindowButton(.closeButton))
        close.performClick(nil)
        #expect(!preview.isFloating)
        preview.toggleFloating()
        #expect(preview.isFloating)
        #expect(window.frame.origin == movedOrigin)
        preview.toggleFloating()
        #expect(!preview.isFloating)
    }
}
