// Puts the logo (frontend/public/logo.svg, rendered by AppKit) on the dark ground of the icon, 1024 px without transparency.
// Usage: make-icon <logo.svg> <out.png>
import AppKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
var full = NSRect(x: 0, y: 0, width: 1024, height: 1024)
guard args.count == 3, let svg = NSImage(contentsOfFile: args[1]), let logo = svg.cgImage(forProposedRect: &full, context: nil, hints: nil) else {
    FileHandle.standardError.write("usage: make-icon <logo.svg> <out.png>\n".data(using: .utf8)!)
    exit(1)
}
let size = 1024
// RGB without alpha: the App Store refuses an icon with an alpha channel.
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(CGColor(srgbRed: 0x16 / 255.0, green: 0x1b / 255.0, blue: 0x22 / 255.0, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
let inset = CGFloat(size) * 0.15
ctx.interpolationQuality = .high
ctx.draw(logo, in: CGRect(x: inset, y: inset, width: CGFloat(size) - 2 * inset, height: CGFloat(size) - 2 * inset))
let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(out, ctx.makeImage()!, nil)
guard CGImageDestinationFinalize(out) else { exit(1) }
