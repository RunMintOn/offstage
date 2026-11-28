import CoreGraphics
import Foundation
import ImageIO
import OffstageProtocol
import ScreenCaptureKit
import UniformTypeIdentifiers

@MainActor
enum Capture {
    static func screenshot(display: DisplayInfo, window: WindowInfo?, path: String) async throws {
        let image = try await image(display: display, window: window, maxWidth: display.width)
        try encode(image, as: .png).write(to: URL(filePath: path), options: .atomic)
    }

    static func encode(_ image: CGImage, as type: UTType) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw OffstageError("image_write", "Could not create the image.", "无法创建图像。")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw OffstageError("image_write", "Could not save the image.", "无法保存图像。")
        }
        return data as Data
    }

    static func image(display: DisplayInfo, window: WindowInfo? = nil, maxWidth: Int) async throws -> CGImage {
        let filter = try await filter(display: display, window: window)
        let bounds = window?.frame ?? display.frame
        let config = SCStreamConfiguration()
        config.width = min(maxWidth, Int(bounds.width * CGFloat(filter.pointPixelScale)))
        config.height = Int((CGFloat(config.width) * bounds.height / bounds.width).rounded())
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    static func filter(display: DisplayInfo, window: WindowInfo? = nil) async throws -> SCContentFilter {
        guard CGPreflightScreenCaptureAccess() else {
            throw OffstageError("screen_recording_required", "Grant offstage Screen Recording access in System Settings.", "请在系统设置中授予 offstage 屏幕录制权限。")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        if let window {
            guard window.displayID == display.id,
                  let target = content.windows.first(where: { $0.windowID == window.id && $0.isOnScreen }),
                  display.frame.insetBy(dx: -1, dy: -1).contains(target.frame) else {
                throw OffstageError("window_outside_display", "The target window has left the virtual display.", "目标窗口已离开虚拟屏。")
            }
            return SCContentFilter(desktopIndependentWindow: target)
        }
        guard let target = content.displays.first(where: { $0.displayID == display.id }) else {
            throw OffstageError("display_not_capturable", "The offstage virtual display is unavailable for capture.", "采集目标中没有 offstage 虚拟屏。")
        }
        return SCContentFilter(display: target, excludingWindows: [])
    }
}
