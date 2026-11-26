import AppKit

enum TrafficLightIcon {
    private enum Light: Int {
        case red, yellow, green
    }

    @MainActor
    static func image(for status: CodexStatus, bright: Bool) -> NSImage {
        let active: Light?
        switch status {
        case .working(_, let executing): active = executing > 0 ? .red : .yellow
        case .idle: active = .green
        case .unavailable: active = nil
        }

        let colors: [(red: CGFloat, green: CGFloat, blue: CGFloat)] = [
            (1.00, 0.20, 0.24),
            (1.00, 0.79, 0.05),
            (0.15, 0.93, 0.26),
        ]
        let image = NSImage(size: NSSize(width: 42, height: 16), flipped: false) { _ in
            for (index, color) in colors.enumerated() {
                let isActive = index == active?.rawValue
                let isBright = isActive && bright
                let radius: CGFloat = isBright ? 6.3 : 4.5
                let center = 7 + CGFloat(index) * 14
                if isBright {
                    NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 0.42).setFill()
                    NSBezierPath(ovalIn: NSRect(x: center - 7, y: 1, width: 14, height: 14)).fill()
                }
                let dot = NSBezierPath(ovalIn: NSRect(x: center - radius, y: 8 - radius, width: 2 * radius, height: 2 * radius))
                let opacity: CGFloat = isBright ? 1 : 0.34
                NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: opacity).setFill()
                dot.fill()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
