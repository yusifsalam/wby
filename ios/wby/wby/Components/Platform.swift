import SwiftUI

#if os(iOS)
import UIKit
#else
import AppKit
#endif

extension Color {
    static var cardBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    static var platformBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

extension ToolbarItemPlacement {
    static var leadingBar: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }

    static var trailingBar: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }
}

enum PlatformText {
    static var refreshHint: String {
        #if os(iOS)
        "Pull down to refresh"
        #else
        "Press ⌘R to refresh"
        #endif
    }

    static var retryHint: String {
        #if os(iOS)
        "Pull down to try again."
        #else
        "Press ⌘R to try again."
        #endif
    }
}

extension EnvironmentValues {
    @Entry var weatherRefreshRequest = 0
}

extension View {
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
