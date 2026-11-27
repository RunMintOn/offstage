import CoreGraphics
import Foundation
import ImageIO

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let color = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "blue"
guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fatalError("PNG unreadable: \(url.path)")
}

// Sample away from the label and title bar. Whole-display captures pass the window's normalized location.
let x = CommandLine.arguments.count > 3 ? Double(CommandLine.arguments[3])! : 0.25
let y = CommandLine.arguments.count > 4 ? Double(CommandLine.arguments[4])! : 1.0 / 3.0
let point = CGRect(x: Int(x * Double(image.width)), y: Int(y * Double(image.height)), width: 1, height: 1)
let sample = image.cropping(to: point)!
var rgba = [UInt8](repeating: 0, count: 4)
rgba.withUnsafeMutableBytes { bytes in
    let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                            bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
}
let dominant = color == "blue" ? 2 : 1
let other = color == "blue" ? 1 : 2
guard Int(rgba[dominant]) > Int(rgba[0]) + 60, Int(rgba[dominant]) > Int(rgba[other]) + 35 else {
    FileHandle.standardError.write(Data("Expected a \(color) fixture frame, got \(rgba)\n".utf8))
    exit(1)
}
