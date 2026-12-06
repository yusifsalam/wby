import Foundation
import WatchConnectivity

final class WatchFavoritesReceiver: NSObject, WCSessionDelegate {
    private let store: FavoritesStore

    init(store: FavoritesStore) {
        self.store = store
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func apply(_ data: Data) {
        guard let favorites = try? JSONDecoder().decode([FavoriteLocation].self, from: data) else { return }
        store.replaceAll(favorites)
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard let data = session.receivedApplicationContext[FavoritesStore.watchContextKey] as? Data else { return }
        Task { @MainActor in apply(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[FavoritesStore.watchContextKey] as? Data else { return }
        Task { @MainActor in apply(data) }
    }
}
