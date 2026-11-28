import AppKit

enum MenuBarIcon: String, CaseIterable {
    case outline, solid

    private static let preferenceKey = "menuBarIcon"

    static func selected(in preferences: UserDefaults = .standard) -> Self {
        preferences.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .outline
    }

    func save(in preferences: UserDefaults) {
        preferences.set(rawValue, forKey: Self.preferenceKey)
    }

    func title(in language: AppLanguage) -> String {
        self == .outline ? language.text("Outline", "细线") : language.text("Solid", "实心")
    }

    var image: NSImage {
        let side: CGFloat = 18
        let artworkScale: CGFloat = 1.12
        let offset = side * (1 - artworkScale) / 2
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let context = NSGraphicsContext.current!.cgContext
            context.translateBy(x: offset, y: offset)
            context.scaleBy(x: artworkScale, y: artworkScale)
            let path = CGMutablePath()
            switch self {
            case .outline:
                Self.addPanel(to: path, [(3.45, 5.3), (8.55, 3.65), (8.55, 14.35), (3.45, 12.7)])
                Self.addPanel(to: path, [(11.4, 4.55), (14.5, 5.6), (14.5, 12.4), (11.4, 13.45)])
                context.addPath(path)
                context.setStrokeColor(gray: 0, alpha: 1)
                context.setLineWidth(1.25 / artworkScale)
                context.setLineJoin(.round)
                context.strokePath()
            case .solid:
                path.move(to: CGPoint(x: 3.5, y: 4.8))
                path.addLine(to: CGPoint(x: 9, y: 3))
                path.addLine(to: CGPoint(x: 9, y: 15))
                path.addLine(to: CGPoint(x: 3.5, y: 13.2))
                path.addQuadCurve(to: CGPoint(x: 2.9, y: 12.4), control: CGPoint(x: 2.9, y: 13))
                path.addLine(to: CGPoint(x: 2.9, y: 5.6))
                path.addQuadCurve(to: CGPoint(x: 3.5, y: 4.8), control: CGPoint(x: 2.9, y: 5))
                path.closeSubpath()
                path.move(to: CGPoint(x: 11.5, y: 3.9))
                path.addLine(to: CGPoint(x: 14.4, y: 4.9))
                path.addQuadCurve(to: CGPoint(x: 15, y: 5.7), control: CGPoint(x: 15, y: 5.1))
                path.addLine(to: CGPoint(x: 15, y: 12.3))
                path.addQuadCurve(to: CGPoint(x: 14.4, y: 13.1), control: CGPoint(x: 15, y: 12.9))
                path.addLine(to: CGPoint(x: 11.5, y: 14.1))
                path.closeSubpath()
                context.addPath(path)
                context.setFillColor(gray: 0, alpha: 1)
                context.fillPath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func addPanel(to path: CGMutablePath, _ points: [(CGFloat, CGFloat)]) {
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
    }
}
