import Foundation
#if os(iOS)
import WidgetKit
#endif

@MainActor
enum WidgetRefresh {
    private static var pending: Task<Void, Never>?

    static func request() {
        #if os(iOS)
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }
}
