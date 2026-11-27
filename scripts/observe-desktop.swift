import AppKit

// Read the foreground app and cursor without sending input or capturing the physical screen.
let clock = ISO8601DateFormatter()
clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
let workspace = NSWorkspace.shared
var previous = ""
let activation = workspace.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
) { note in
    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
    let time = ISO8601DateFormatter.string(from: Date(), timeZone: .gmt,
                                           formatOptions: [.withInternetDateTime, .withFractionalSeconds])
    let line = "\(time)\tactivate\t\(app.bundleIdentifier ?? String(app.processIdentifier))\n"
    FileHandle.standardOutput.write(Data(line.utf8))
}
withExtendedLifetime(activation) {
    while true {
        let app = workspace.frontmostApplication
        let cursor = CGEvent(source: nil)?.location ?? .zero
        let state = "\(app?.bundleIdentifier ?? String(app?.processIdentifier ?? 0))\t\(Int(cursor.x))\t\(Int(cursor.y))"
        if state != previous {
            FileHandle.standardOutput.write(Data("\(clock.string(from: Date()))\tsample\t\(state)\n".utf8))
            previous = state
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
}
