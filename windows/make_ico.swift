// Renders the macOS icon SVG into a Windows .ico. Usage: swift make_ico.swift <icon.svg> <out.ico>
// Author: chillboizz
// The SVG follows the macOS icon grid (824px tile inside a 1024px canvas); Windows icons fill
// the whole square, so the tile is scaled up to the edges.

import AppKit

let args = CommandLine.arguments
guard args.count == 3, let svg = NSImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    FileHandle.standardError.write("usage: make_ico.swift <icon.svg> <out.ico>\n".data(using: .utf8)!)
    exit(1)
}

let tile = 824.0, canvas = 1024.0, margin = (canvas - tile) / 2

func png(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let scale = Double(size) / tile
    svg.draw(in: NSRect(x: -margin * scale, y: -margin * scale, width: canvas * scale, height: canvas * scale))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// ICO = ICONDIR header + one ICONDIRENTRY per image + the PNG images.
let sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
let images = sizes.map(png)
var ico = Data()
func le16(_ v: Int) { ico.append(contentsOf: [UInt8(v & 0xff), UInt8(v >> 8 & 0xff)]) }
func le32(_ v: Int) { le16(v & 0xffff); le16(v >> 16 & 0xffff) }
le16(0); le16(1); le16(sizes.count)
var offset = 6 + 16 * sizes.count
for (size, image) in zip(sizes, images) {
    ico.append(UInt8(size >= 256 ? 0 : size)) // width (0 = 256)
    ico.append(UInt8(size >= 256 ? 0 : size)) // height
    ico.append(0); ico.append(0)               // palette size, reserved
    le16(1); le16(32)                          // planes, bits per pixel
    le32(image.count); le32(offset)
    offset += image.count
}
images.forEach { ico.append($0) }
try ico.write(to: URL(fileURLWithPath: args[2]))
