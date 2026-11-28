#!/usr/bin/env swift
// 从生成的原图重排 App 图标，输出 1024 母版与 iconset。
// 用法: swift scripts/build-app-icon.swift <原图.png> <母版输出.png> <iconset 目录>

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Apple macOS 图标网格：1024 画布，图案 824 见方，四边留白 100，圆角半径 185.4
let canvas = 1024
let box = 824.0
let cornerRadius = 185.4

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

func measure(_ buffer: [UInt8], _ width: Int, _ height: Int, _ test: (Int, Int, Int) -> Bool) -> (Int, Int, Int, Int) {
    var x0 = width, x1 = -1, y0 = height, y1 = -1
    for y in 0..<height {
        for x in 0..<width {
            let i = (y * width + x) * 4
            guard test(Int(buffer[i]), Int(buffer[i + 2]), Int(buffer[i + 3])) else { continue }
            if x < x0 { x0 = x }
            if x > x1 { x1 = x }
            if y < y0 { y0 = y }
            if y > y1 { y1 = y }
        }
    }
    return (x0, x1, y0, y1)
}

let args = CommandLine.arguments
guard args.count == 4 else { fail("用法: build-app-icon.swift <原图.png> <母版输出.png> <iconset 目录>") }
let sourcePath = args[1], masterPath = args[2], iconsetPath = args[3]

guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: sourcePath) as CFURL, nil),
      let art = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("打不开原图 \(sourcePath)") }
let artWidth = art.width, artHeight = art.height

// 1. 原图上图案的实心边界。缓冲行号自图像顶部。
var probe = [UInt8](repeating: 0, count: artWidth * artHeight * 4)
guard let probeContext = CGContext(data: &probe, width: artWidth, height: artHeight, bitsPerComponent: 8,
                                   bytesPerRow: artWidth * 4, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("建不了探测画布") }
probeContext.draw(art, in: CGRect(x: 0, y: 0, width: artWidth, height: artHeight))
let shape = measure(probe, artWidth, artHeight) { _, _, alpha in alpha >= 128 }
let side = Double(shape.1 - shape.0 + 1), tall = Double(shape.3 - shape.2 + 1)
let scale = box / side

// 2. 只有一个等比系数，同时作用在两个轴上。图案比正方高出的部分由圆角矩形蒙版裁掉。
let cgTop = Double(artHeight - (shape.3 + 1)), cgBottom = Double(artHeight - shape.2)
let translateX = Double(canvas) / 2 - scale * Double(shape.0 + shape.1 + 1) / 2
let translateY = Double(canvas) / 2 - scale * (cgTop + cgBottom) / 2

var pixels = [UInt8](repeating: 0, count: canvas * canvas * 4)
guard let context = CGContext(data: &pixels, width: canvas, height: canvas, bitsPerComponent: 8,
                              bytesPerRow: canvas * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("建不了画布") }
context.interpolationQuality = .high
let inset = (Double(canvas) - box) / 2
context.addPath(CGPath(roundedRect: CGRect(x: inset, y: inset, width: box, height: box),
                       cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
context.clip()
context.translateBy(x: translateX, y: translateY)
context.scaleBy(x: scale, y: scale)
context.draw(art, in: CGRect(x: 0, y: 0, width: artWidth, height: artHeight))
guard let master = context.makeImage() else { fail("生成母版失败") }

// 3. 核对
let result = measure(pixels, canvas, canvas) { _, _, alpha in alpha >= 128 }
let artBox = measure(pixels, canvas, canvas) { r, b, alpha in alpha > 200 && r > 90 && r - b > 50 }
print(String(format: "原图图案 %.0f×%.0f  等比 %.4f  绘制 %.1f×%.1f", side, tall, scale, side * scale, tall * scale))
print("成品图案 \(result.1 - result.0 + 1)×\(result.3 - result.2 + 1)  留白 左\(result.0) 右\(canvas - 1 - result.1) 上\(result.2) 下\(canvas - 1 - result.3)")
print("朱红图案 \(artBox.1 - artBox.0 + 1)×\(artBox.3 - artBox.2 + 1)  离图案边 左\(artBox.0 - result.0) 右\(result.1 - artBox.1) 上\(artBox.2 - result.2) 下\(result.3 - artBox.3)")

func write(_ image: CGImage, to path: String) {
    guard let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL,
                                                            UTType.png.identifier as CFString, 1, nil) else { fail("写不了 \(path)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("写不了 \(path)") }
}
write(master, to: masterPath)

// 4. iconset
try? FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)
let variants: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
for (size, name) in variants {
    var scaled = [UInt8](repeating: 0, count: size * size * 4)
    guard let small = CGContext(data: &scaled, width: size, height: size, bitsPerComponent: 8,
                                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("缩放出错") }
    small.interpolationQuality = .high
    small.draw(master, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let image = small.makeImage() else { fail("缩放出错") }
    write(image, to: (iconsetPath as NSString).appendingPathComponent(name))
}
print("已写出 \(masterPath) 和 \(iconsetPath)")
