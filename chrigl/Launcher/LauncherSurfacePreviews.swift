#if DEBUG
import SwiftUI

private enum LauncherPreviewData {
    static let applications: [InstalledApplication] = [
        ("Calculator", "com.apple.calculator"),
        ("Calendar", "com.apple.iCal"),
        ("Mail", "com.apple.mail"),
        ("Maps", "com.apple.Maps"),
        ("Music", "com.apple.Music"),
        ("Notes", "com.apple.Notes"),
        ("Photos", "com.apple.Photos"),
        ("Reminders", "com.apple.reminders")
    ].map { name, bundleIdentifier in
        InstalledApplication(
            bundleURL: URL(fileURLWithPath: "/System/Applications/\(name).app", isDirectory: true),
            displayName: name,
            bundleIdentifier: bundleIdentifier,
            searchableNames: [name]
        )
    }

    static let calculation = CalculationValue(displayText: "1,000", copyText: "1000")
}

private struct LauncherPreviewStage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.orange, .pink, .indigo, .teal],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            content()
                .frame(width: 680)
        }
        .frame(width: 780, height: 560)
    }
}

/// Builds a `LauncherSurface` with inert handlers, so each preview only states
/// the few inputs that distinguish it.
private func previewSurface(
    query: Binding<String>,
    content: LauncherContent,
    list: LauncherList = LauncherList(),
    selectedIndex: Int? = nil,
    isRefreshing: Bool = false,
    copied: Bool = false,
    loginSetting: LoginSettingValues = .disabled
) -> LauncherSurface {
    LauncherSurface(
        query: query,
        content: content,
        list: list,
        selectedIndex: selectedIndex,
        isRefreshing: isRefreshing,
        copied: copied,
        loginSetting: loginSetting,
        onMove: { _ in },
        onSelect: { _ in },
        onActivate: { _ in },
        onSubmit: {},
        onEscape: {}
    )
}

#Preview("Results") {
    @Previewable @State var query = ""
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .applications(Array(LauncherPreviewData.applications.prefix(4))),
            list: LauncherListBuilder.idle(
                query: "",
                applications: Array(LauncherPreviewData.applications.prefix(4)),
                hasEnteredSettings: true
            ),
            selectedIndex: 0
        )
    }
}

#Preview("Scrolling selection") {
    @Previewable @State var query = ""
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .applications(LauncherPreviewData.applications),
            list: LauncherListBuilder.idle(
                query: "",
                applications: LauncherPreviewData.applications,
                hasEnteredSettings: true
            ),
            selectedIndex: 6
        )
    }
}

#Preview("No results") {
    @Previewable @State var query = "xyz"
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .applications([]),
            list: LauncherListBuilder.idle(
                query: "",
                applications: [],
                hasEnteredSettings: true
            )
        )
    }
}

#Preview("Searching") {
    @Previewable @State var query = ""
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .applications([]),
            list: LauncherListBuilder.idle(
                query: "",
                applications: [],
                hasEnteredSettings: true
            ),
            isRefreshing: true
        )
    }
}

#Preview("Calculation") {
    @Previewable @State var query = "125 * 8"
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .calculation(LauncherPreviewData.calculation)
        )
    }
}

#Preview("Calculation copied") {
    @Previewable @State var query = "125 * 8"
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .calculation(LauncherPreviewData.calculation),
            copied: true
        )
    }
}

#Preview("Calculation error") {
    @Previewable @State var query = "1 / 0"
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .calculationFailure(.divisionByZero)
        )
    }
}

#Preview("Setup + apps") {
    @Previewable @State var query = ""
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .applications(Array(LauncherPreviewData.applications.prefix(4))),
            list: LauncherListBuilder.idle(
                query: "",
                applications: Array(LauncherPreviewData.applications.prefix(4)),
                hasEnteredSettings: false
            ),
            selectedIndex: 0
        )
    }
}

#Preview("Settings") {
    @Previewable @State var query = "/"
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .applications([]),
            list: LauncherListBuilder.settings(
                matching: SettingsCommand.allCases,
                showsCard: true
            ),
            selectedIndex: 0,
            loginSetting: .enabled
        )
    }
}

#Preview("Dark") {
    @Previewable @State var query = ""
    LauncherPreviewStage {
        previewSurface(
            query: $query,
            content: .applications(Array(LauncherPreviewData.applications.prefix(4))),
            list: LauncherListBuilder.idle(
                query: "",
                applications: Array(LauncherPreviewData.applications.prefix(4)),
                hasEnteredSettings: true
            ),
            selectedIndex: 0
        )
    }
    .preferredColorScheme(.dark)
}
#endif
