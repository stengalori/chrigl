import AppKit
import SwiftUI

/// Borderless panel that can become key without activating chrigl, so typing
/// goes to the launcher while the previously active app stays frontmost. It
/// also intercepts ⌘C before the text field when a calculation can be copied.
final class LauncherPanel: NSPanel {
    /// Gives the launcher a chance to consume ⌘C before the focused text field.
    /// Returning `false` lets normal text copying continue.
    var copyShortcutHandler: (() -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isCopyShortcut(event), copyShortcutHandler?() == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func isCopyShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }

        let relevantModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        guard event.modifierFlags.intersection(relevantModifiers) == .command else {
            return false
        }
        return event.charactersIgnoringModifiers?.lowercased() == "c"
    }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isOpaque = false
        backgroundColor = .clear
        // macOS 26 draws a 1px black stroke around transparent borderless
        // windows when the system shadow is enabled, so the panel has none.
        hasShadow = false
        isMovableByWindowBackground = false
        animationBehavior = .none
        isReleasedWhenClosed = false
    }
}

/// Owns the launcher panel and the application catalog it presents.
@MainActor
final class LauncherPanelController: NSObject, NSWindowDelegate {
    private enum Metrics {
        static let panelWidth: CGFloat = 680
        static let topInsetFraction: CGFloat = 0.22
        static let minimumTopInset: CGFloat = 120
        static let minimumHeight: CGFloat = 64
    }

    private let panel = LauncherPanel()
    private lazy var catalog = ApplicationCatalog(
        homeApplicationsURL: { [weak self] in self?.settings.homeApplications.resolveURL() }
    )
    private let evaluators = LauncherQueryEvaluators(
        conversions: ConversionEngine(),
        calculations: CalculationEngine()
    )
    private let settings = LauncherSettings()
    private let session = LauncherSession()
    private var isShown = false
    private var contentHeight = Metrics.minimumHeight

    override init() {
        super.init()
        panel.delegate = self
        panel.copyShortcutHandler = { [weak self] in
            self?.session.copyIfAvailable() ?? false
        }
    }

    func toggle() {
        if isShown {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard !isShown else { return }
        isShown = true
        session.reset()

        let root = LauncherView(
            catalog: catalog,
            evaluators: evaluators,
            settings: settings,
            session: session,
            onDismiss: { [weak self] in self?.hide() },
            onHeightChange: { [weak self] height in self?.contentHeightDidChange(height) }
        )
        // A fresh hosting view per presentation resets query, selection and focus.
        let hostingView = NSHostingView(rootView: root)
        // The controller owns the panel's geometry; don't let the hosting view's
        // intrinsic-size constraints drive the window frame through Auto Layout.
        hostingView.sizingOptions = []

        withoutImplicitAnimation {
            panel.contentView = hostingView
            placePanel(height: contentHeight)
            panel.contentView?.layoutSubtreeIfNeeded()
        }

        Task { await catalog.prepareForPresentation() }
        Task { await settings.load() }

        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        panel.orderOut(nil)
        session.reset()
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // A modal panel (such as the Applications folder chooser) takes key
        // away from the launcher without the user intending to dismiss it.
        guard NSApp.modalWindow == nil else { return }
        hide()
    }

    // MARK: - Layout

    private func contentHeightDidChange(_ height: CGFloat) {
        guard height > 0 else { return }
        contentHeight = height
        guard isShown, abs(panel.frame.height - height) > 0.5 else { return }
        withoutImplicitAnimation {
            resizeKeepingTopEdge(height: height)
        }
    }

    private func placePanel(height: CGFloat) {
        let visibleFrame = activeScreen?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: Metrics.panelWidth, height: height)
        let topInset = max(visibleFrame.height * Metrics.topInsetFraction, Metrics.minimumTopInset)
        let topY = visibleFrame.maxY - topInset
        let clampedHeight = min(height, visibleFrame.height)
        let width = min(Metrics.panelWidth, visibleFrame.width)
        let originX = min(
            max(visibleFrame.midX - width / 2, visibleFrame.minX),
            visibleFrame.maxX - width
        )

        setPanelFrame(
            NSRect(x: originX, y: topY - clampedHeight, width: width, height: clampedHeight)
        )
    }

    private func resizeKeepingTopEdge(height: CGFloat) {
        var frame = panel.frame
        let topY = frame.maxY
        frame.size.height = height
        frame.origin.y = topY - height
        setPanelFrame(frame)
    }

    private func setPanelFrame(_ frame: NSRect) {
        panel.setFrame(frame, display: true)
    }

    /// Keeps AppKit from implicitly animating frame or hosting-view layout
    /// changes while SwiftUI is still laying out freshly installed content.
    private func withoutImplicitAnimation(_ body: () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            body()
        }
    }

    private var activeScreen: NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }
}
