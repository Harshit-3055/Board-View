import CoreGraphics

enum BoardMark {
    /// Normalized 100-point mark shared by the navigation header and app icon.
    static func draw(in c: CGContext, size: CGFloat, ink: CGColor) {
        c.saveGState()
        c.scaleBy(x: size / 100, y: size / 100)
        c.setStrokeColor(ink)
        c.setFillColor(ink)
        c.setLineCap(.round)
        c.setLineWidth(8)
        c.translateBy(x: 50, y: 50)
        for _ in 0..<4 {
            c.move(to: .init(x: -42, y: -24))
            c.addLine(to: .init(x: -42, y: -31))
            c.addQuadCurve(to: .init(x: -31, y: -42), control: .init(x: -42, y: -42))
            c.addLine(to: .init(x: -24, y: -42))
            c.strokePath()
            for x in [-10, 0, 10] {
                c.fill(CGRect(x: x - 3, y: -28, width: 6, height: 12))
            }
            c.rotate(by: .pi / 2)
        }
        for r in [CGFloat(21), 10] {
            c.addPath(CGPath(roundedRect: CGRect(x: -r, y: -r, width: r * 2, height: r * 2),
                             cornerWidth: r / 4, cornerHeight: r / 4, transform: nil))
        }
        c.fillPath(using: .evenOdd)
        c.restoreGState()
    }
}
