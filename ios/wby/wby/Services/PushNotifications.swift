import Observation
import OSLog
import UIKit
import UserNotifications

/// Push notifications for the app: permission, the device token, keeping the
/// server's registration in step with the notification settings, and opening
/// the place a tapped notification is about.
@Observable
final class PushNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushNotifications()

    let settings: NotificationSettingsStore
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var deviceToken: String?
    /// The place of the notification the user tapped, until the pager has
    /// opened it.
    var openedPlaceID: String?

    private let service = WeatherService()
    private let defaults = UserDefaults.standard
    private let logger = Logger(subsystem: "fi.yusif.wby", category: "push")

    private static let tokenKey = "pushDeviceToken"
    private static let sentKey = "pushRegistrationSent"
    private static let sentAtKey = "pushRegistrationSentAt"
    private static let resendAfter: TimeInterval = 7 * 24 * 60 * 60

    init(settings: NotificationSettingsStore = NotificationSettingsStore()) {
        self.settings = settings
        deviceToken = defaults.string(forKey: Self.tokenKey)
        super.init()
    }

    var isAllowed: Bool {
        switch authorization {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    /// Call once at launch.
    func start() {
        UNUserNotificationCenter.current().delegate = self
        Task {
            await refreshAuthorization()
        }
    }

    /// Reads the permission again, and asks Apple for the device token when
    /// some place wants notifications.
    func refreshAuthorization() async {
        authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if isAllowed, settings.hasEnabledPlace {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// Asks for permission the first time a notification is switched on.
    func requestAuthorizationIfNeeded() async {
        await refreshAuthorization()
        guard authorization == .notDetermined else { return }
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("Notification permission request failed: \(error.localizedDescription)")
        }
        await refreshAuthorization()
    }

    func didRegister(deviceToken token: Data) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        guard hex != deviceToken else { return }
        deviceToken = hex
        defaults.set(hex, forKey: Self.tokenKey)
    }

    func didFailToRegister(_ error: Error) {
        logger.error("Remote notification registration failed: \(error.localizedDescription)")
    }

    // MARK: - Registration

    private nonisolated struct Registration: Encodable {
        struct Place: Encodable {
            let id: String
            let name: String
            let lat: Double
            let lon: Double
            let warningSeverity: String?
            let warningMarine: Bool
            let rainStart: Bool
            let rainStop: Bool
            let auroraLevel: String?
            let summaryMinute: Int?

            enum CodingKeys: String, CodingKey {
                case id, name, lat, lon
                case warningSeverity = "warning_severity"
                case warningMarine = "warning_marine"
                case rainStart = "rain_start"
                case rainStop = "rain_stop"
                case auroraLevel = "aurora_level"
                case summaryMinute = "summary_minute"
            }
        }

        let token: String
        let environment: String
        let places: [Place]
    }

    private static var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    /// Sends the server what each place should notify about, when that
    /// differs from what it was last sent. Without permission the server is
    /// told to forget the device.
    func sync(places: [NotificationPlace]) async {
        settings.prune(keeping: Set(places.map(\.id)))
        guard let deviceToken else { return }

        let registered = isAllowed ? places.compactMap(registrationPlace) : []
        let registration = Registration(token: deviceToken, environment: Self.environment, places: registered)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let body = try? encoder.encode(registration) else { return }

        let lastSent = defaults.data(forKey: Self.sentKey)
        if lastSent == nil, registered.isEmpty { return }
        let sentAt = defaults.object(forKey: Self.sentAtKey) as? Date ?? .distantPast
        if body == lastSent, Date().timeIntervalSince(sentAt) < Self.resendAfter { return }

        do {
            try await service.registerPushDevice(body)
            defaults.set(body, forKey: Self.sentKey)
            defaults.set(Date(), forKey: Self.sentAtKey)
        } catch {
            logger.error("Push registration failed: \(error.localizedDescription)")
        }
    }

    private func registrationPlace(_ place: NotificationPlace) -> Registration.Place? {
        let wanted = settings[placeID: place.id]
        guard wanted.isEnabled, let latitude = place.latitude, let longitude = place.longitude else { return nil }
        return Registration.Place(
            id: place.id,
            name: place.name,
            lat: (latitude * 100).rounded() / 100,
            lon: (longitude * 100).rounded() / 100,
            warningSeverity: wanted.warnings ? wanted.warningSeverity.rawValue : nil,
            warningMarine: wanted.warnings && wanted.marineWarnings,
            rainStart: wanted.rainStarting,
            rainStop: wanted.rainStopping,
            auroraLevel: wanted.aurora ? wanted.auroraLevel.rawValue : nil,
            summaryMinute: wanted.dailySummary ? wanted.summaryMinute : nil
        )
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// UIKit requires the completion handler on the main thread, which the
    /// async form of this method does not give it.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let placeID = response.notification.request.content.userInfo["place"] as? String
        nonisolated(unsafe) let completionHandler = completionHandler
        Task { @MainActor in
            if let placeID {
                openedPlaceID = placeID
            }
            completionHandler()
        }
    }
}
