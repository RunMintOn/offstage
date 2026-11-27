import AppKit
import Testing
@testable import OffstageHost

@MainActor
struct PermissionPanelTests {
    @Test func iconPickerAppliesSelectionImmediatelyAndRestoresItWhenReopened() throws {
        _ = NSApplication.shared
        let suite = "offstage.permission-panel-tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var applied: MenuBarIcon?

        let panel = PermissionPanel(preferences: defaults, iconChanged: { applied = $0 }) { _ in }
        let picker = try #require(iconPicker(in: panel.window?.contentView))
        #expect(picker.isEnabled)
        let initialSegment = picker.selectedSegment
        #expect(initialSegment == 0)
        #expect(picker.label(forSegment: 0) == "细线")

        picker.selectedSegment = 1
        let action = try #require(picker.action)
        #expect(picker.sendAction(action, to: picker.target))
        #expect(applied == .solid)

        let reopened = PermissionPanel(preferences: defaults, iconChanged: { _ in }) { _ in }
        let restored = try #require(iconPicker(in: reopened.window?.contentView))
        #expect(restored.selectedSegment == 1)
        #expect(restored.label(forSegment: 1) == "实心")
    }

    private func iconPicker(in view: NSView?) -> NSSegmentedControl? {
        guard let view else { return nil }
        if let picker = view as? NSSegmentedControl { return picker }
        return view.subviews.lazy.compactMap { iconPicker(in: $0) }.first
    }
}
