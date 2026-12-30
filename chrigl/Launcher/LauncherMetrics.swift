import AppKit

enum LauncherStyle {
    /// Shared by the panel's AppKit glass backing and the SwiftUI previews.
    static let cornerRadius: CGFloat = 20
}

enum LauncherMetrics {
    static let rowHeight: CGFloat = 46
    static let calculationRowHeight: CGFloat = 58
    static let rowSpacing: CGFloat = 2
    static let listInset: CGFloat = 8
    static let headerHeight: CGFloat = 22
    static let dividerInset: CGFloat = 4
    static let dividerHeight: CGFloat = 1
    static let cardHeight: CGFloat = 58
    /// Bottom space below the scroll viewport, at least the corner radius so
    /// the scroll indicator never reaches the curved edge of the glass.
    static let listBottomClearance: CGFloat = LauncherStyle.cornerRadius + 4
}
