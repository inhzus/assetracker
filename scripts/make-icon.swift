// Render an SVG into a macOS .icns using AppKit's native SVG support + iconutil.
// Usage: swift scripts/make-icon.swift <in.svg> <out.icns> [preview.png]
import AppKit

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write("usage: make-icon.swift <in.svg> <out.icns> [preview.png]\n".data(using: .utf8)!)
    exit(2)
}
let svgURL = URL(fileURLWithPath: args[1])
let icnsURL = URL(fileURLWithPath: args[2])

guard let svg = NSImage(contentsOf: svgURL) else {
    FileHandle.standardError.write("cannot load \(svgURL.path)\n".data(using: .utf8)!)
    exit(1)
}

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    svg.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = fm.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: iconset) }

for base in [16, 32, 128, 256, 512] {
    try png(base).write(to: iconset.appending(path: "icon_\(base)x\(base).png"))
    try png(base * 2).write(to: iconset.appending(path: "icon_\(base)x\(base)@2x.png"))
}
if args.count >= 4 {
    try png(1024).write(to: URL(fileURLWithPath: args[3]))
}

try fm.createDirectory(at: icnsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", icnsURL.path]
try p.run()
p.waitUntilExit()
exit(p.terminationStatus)
