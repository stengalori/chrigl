import AppKit
import SwiftUI

struct InfoCardView: View {
    let card: InfoCard

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(card.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
            Text(card.message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(0.10))
        }
        .accessibilityElement(children: .combine)
    }
}

struct ApplicationRow: View {
    let application: InstalledApplication
    let isSelected: Bool
    let reduceMotion: Bool

    var body: some View {
        LauncherRowChrome(isSelected: isSelected, reduceMotion: reduceMotion, typeTag: nil) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: application.bundleURL.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            Text(application.displayName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

struct SettingsRow: View {
    let title: String
    let caption: String
    let captionColor: Color
    let typeTag: String?
    let isSelected: Bool
    let reduceMotion: Bool

    var body: some View {
        LauncherRowChrome(isSelected: isSelected, reduceMotion: reduceMotion, typeTag: typeTag) {
            Image(systemName: "gearshape")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(caption)
                .font(.system(size: 13))
                .foregroundStyle(captionColor)
                .lineLimit(1)
        }
    }
}

/// Shared row background, selection highlight, and return-key hint.
struct LauncherRowChrome<Content: View>: View {
    let isSelected: Bool
    let reduceMotion: Bool
    let typeTag: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 8) {
            content()

            Spacer(minLength: 8)

            if let typeTag {
                Text(typeTag)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityHidden(true)
            }

            if isSelected {
                Image(systemName: "return")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: LauncherMetrics.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: isSelected)
    }
}
