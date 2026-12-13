import AppKit

final class NotificationBadge: NSView {
    static let diameter: CGFloat = 18

    var label: String? {
        didSet {
            isHidden = label == nil
            needsDisplay = true
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ label: String?, at buttonFrame: NSRect) {
        let width = (label?.count ?? 0) > 2 ? CGFloat(26) : Self.diameter
        frame = NSRect(
            x: buttonFrame.maxX + 5 - width,
            y: buttonFrame.maxY - Self.diameter + 3,
            width: width,
            height: Self.diameter
        )
        self.label = label
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let label else { return }
        NSColor.systemRed.setFill()
        let radius = Self.diameter / 2
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius).fill()

        let text = NSAttributedString(
            string: label,
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.monospacedDigitSystemFont(ofSize: label.count > 2 ? 9 : 11, weight: .semibold),
            ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}
