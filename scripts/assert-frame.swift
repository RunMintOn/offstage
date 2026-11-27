import CoreGraphics
import Foundation
import ImageIO

let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fatalError("PNG unreadable: \(url.path)")
}

// The primary fixture has a saturated blue background, away from the label and title bar.
let point = CGRect(x: image.width / 4, y: image.height / 3, width: 1, height: 1)
let sample = image.cropping(to: point)!
var rgba = [UInt8](repeating: 0, count: 4)
rgba.withUnsafeMutableBytes { bytes in
    let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                            bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
}
guard Int(rgba[2]) > Int(rgba[0]) + 70, Int(rgba[2]) > Int(rgba[1]) + 35 else {
    fatalError("Expected a blue fixture frame, got \(rgba)")
}
