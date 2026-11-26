import AppKit

for (status, active) in [
    (CodexStatus.working(active: 1, executing: 1), Optional(0)),
    (.working(active: 1, executing: 0), Optional(1)),
    (.idle, Optional(2)),
    (.unavailable, nil)
] {
    let dim = TrafficLightIcon.image(for: status, bright: false)
    let dimBitmap = NSBitmapImageRep(data: dim.tiffRepresentation!)!
    let image = TrafficLightIcon.image(for: status, bright: true)
    precondition(!image.isTemplate)
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    var rgba: [(CGFloat, CGFloat, CGFloat, CGFloat)] = []
    for i in 0..<3 {
        let x = Int(CGFloat(7 + 14 * i) * CGFloat(bitmap.pixelsWide) / 42)
        let c = bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
        let dimColor = dimBitmap.colorAt(x: x, y: dimBitmap.pixelsHigh / 2)!
        rgba.append((c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent))
        precondition((0.30...0.38).contains(dimColor.alphaComponent))
        precondition(i == active ? c.alphaComponent > 0.95 : abs(c.alphaComponent - dimColor.alphaComponent) < 0.005)
        if i == active {
            let nearEdge = Int((CGFloat(7 + 14 * i) - 5.5) * CGFloat(bitmap.pixelsWide) / 42)
            let edge = bitmap.colorAt(x: nearEdge, y: bitmap.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
            precondition(edge.alphaComponent > 0.85)
            precondition(abs(edge.redComponent - c.redComponent) < 0.03)
            precondition(abs(edge.greenComponent - c.greenComponent) < 0.03)
            precondition(abs(edge.blueComponent - c.blueComponent) < 0.03)
        }
    }
    precondition(rgba[0].0 > rgba[0].1 && rgba[0].0 > rgba[0].2)
    precondition(rgba[1].0 > 0.85 && rgba[1].1 > 0.6 && rgba[1].2 < 0.3)
    precondition(rgba[2].1 > rgba[2].0 && rgba[2].1 > rgba[2].2)
}
print("Verified three colored dots and bright/dim alpha for red, yellow, green and unavailable.")
