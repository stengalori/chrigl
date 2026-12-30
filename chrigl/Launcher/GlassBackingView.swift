import AppKit
import SwiftUI

/// AppKit's Liquid Glass backing. SwiftUI's `.glassEffect` only samples other
/// content inside the same window, which renders a dark backing in a
/// transparent launcher panel; `NSGlassEffectView` samples the desktop behind
/// the window, which is what a floating launcher needs.
struct GlassBackingView: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> GlassClippingView {
        let container = GlassClippingView(cornerRadius: cornerRadius)
        let glassView = NSGlassEffectView()
        glassView.style = .regular
        glassView.cornerRadius = cornerRadius
        glassView.frame = container.bounds
        glassView.autoresizingMask = [.width, .height]
        container.addSubview(glassView)
        return container
    }

    func updateNSView(_ container: GlassClippingView, context: Context) {
        container.cornerRadius = cornerRadius
    }
}

/// Clips the glass to the panel's rounded shape. `NSGlassEffectView` leaves
/// dark residue in its square corners outside the corner radius, which the
/// window server also sees as the window body.
final class GlassClippingView: NSView {
    var cornerRadius: CGFloat {
        didSet { applyCornerRadius() }
    }

    init(cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
        applyCornerRadius()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func applyCornerRadius() {
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }
}
