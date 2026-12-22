import CoreGraphics
import Foundation
import ImageIO

@main enum AppIcon {
    static func main() {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                          bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let g = CGGradient(colorSpace: space, colorComponents: [0.59, 1, 0.69, 1, 0.12, 0.86, 0.65, 1],
                           locations: [0, 1], count: 2)!
        c.drawLinearGradient(g, start: CGPoint(x: 102, y: 1024), end: CGPoint(x: 800, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.translateBy(x: 164, y: 164)
        BoardMark.draw(in: c, size: 696, ink: CGColor(red: 0.036, green: 0.087, blue: 0.094, alpha: 1))
        let url = URL(fileURLWithPath: "Board View/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
        let dst = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, c.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dst))
    }
}
