import CoreGraphics

enum DisplayCorner: String, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var title: String {
        switch self {
        case .topLeft: ui("Top Left", "左上角")
        case .topRight: ui("Top Right", "右上角")
        case .bottomLeft: ui("Bottom Left", "左下角")
        case .bottomRight: ui("Bottom Right", "右下角")
        }
    }

    func origin(for size: CGSize, beside displays: [CGRect]) -> CGPoint? {
        let onLeft = self == .topLeft || self == .bottomLeft
        let onTop = self == .topLeft || self == .topRight
        let edge = onLeft ? displays.map(\.minX).min() : displays.map(\.maxX).max()
        guard let edge else { return nil }
        // Use an actual display corner, even if the outer edges are staggered.
        let aligned = displays.filter { (onLeft ? $0.minX : $0.maxX) == edge }
        guard let y = onTop ? aligned.map(\.minY).min() : aligned.map(\.maxY).max() else { return nil }
        return CGPoint(x: onLeft ? edge - size.width : edge, y: onTop ? y - size.height : y)
    }
}
