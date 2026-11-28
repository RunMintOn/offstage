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
        AppLanguage.english.save(in: defaults)
        var applied: MenuBarIcon?

        let panel = PermissionPanel(preferences: defaults, iconChanged: { applied = $0 }) { _ in }
        let picker = try #require(iconPicker(in: panel.window?.contentView))
        #expect(picker.isEnabled)
        let initialSegment = picker.selectedSegment
        #expect(initialSegment == 0)
        #expect(picker.label(forSegment: 0) == "Outline")

        picker.selectedSegment = 1
        let action = try #require(picker.action)
        #expect(picker.sendAction(action, to: picker.target))
        #expect(applied == .solid)

        let reopened = PermissionPanel(preferences: defaults, iconChanged: { _ in }) { _ in }
        let restored = try #require(iconPicker(in: reopened.window?.contentView))
        #expect(restored.selectedSegment == 1)
        #expect(restored.label(forSegment: 1) == "Solid")
    }

    @Test func changingLanguageRefreshesTheOpenPanelAndPersists() throws {
        _ = NSApplication.shared
        let suite = "offstage.permission-panel-tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        AppLanguage.english.save(in: defaults)
        var updates = 0
        let panel = PermissionPanel(preferences: defaults, iconChanged: { _ in },
                                    languageChanged: { updates += 1 }) { _ in }
        #expect(panel.window?.title == "Permissions & Appearance")
        let picker = try #require(control(NSPopUpButton.self, in: panel.window?.contentView))
        picker.selectItem(withTitle: "简体中文")
        let action = try #require(picker.action)
        #expect(picker.sendAction(action, to: picker.target))
        #expect(updates == 1)
        #expect(panel.window?.title == "权限与外观")
        #expect(iconPicker(in: panel.window?.contentView)?.label(forSegment: 0) == "细线")

        let reopened = PermissionPanel(preferences: defaults, iconChanged: { _ in }) { _ in }
        #expect(reopened.window?.title == "权限与外观")
    }

    private func iconPicker(in view: NSView?) -> NSSegmentedControl? { control(NSSegmentedControl.self, in: view) }

    private func control<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        guard let view else { return nil }
        if let match = view as? T { return match }
        return view.subviews.lazy.compactMap { control(type, in: $0) }.first
    }
}
