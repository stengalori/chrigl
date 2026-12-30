import SwiftUI

/// The large single-line row that shows a calculation or conversion result.
struct LauncherResultRow: View {
    let displayText: String
    let swatch: ColorSwatch?
    let copied: Bool
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 12) {
            if let swatch {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(
                        red: swatch.red,
                        green: swatch.green,
                        blue: swatch.blue
                    ))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(.primary.opacity(0.15))
                    }
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            }

            Text(displayText)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .truncationMode(.middle)

            Spacer(minLength: 12)

            Group {
                if copied {
                    Text("Copied")
                        .foregroundStyle(Color.accentColor)
                } else {
                    Text("↵ Copy · ⌘C")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: LauncherMetrics.calculationRowHeight)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.18))
        }
        .padding(.horizontal, LauncherMetrics.listInset)
        .padding(.bottom, LauncherMetrics.listBottomClearance)
        .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: copied)
        .accessibilityElement(children: .combine)
    }
}
