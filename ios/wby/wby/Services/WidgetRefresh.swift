import Foundation
import WidgetKit

@MainActor
enum WidgetRefresh {
    private static var pending: Task<Void, Never>?

    static func request() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
