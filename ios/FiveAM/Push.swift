import UIKit
import UserNotifications

// Пуш-уведомления: разрешение, токен устройства, показ в открытом приложении и переход по нажатию.
//
// Чтобы пуши приходили, нужен платный Apple Developer и включённая возможность Push Notifications
// в Xcode-проекте (Signing & Capabilities). В формате App Playground регистрация вернёт ошибку —
// приложение это переживёт, лента уведомлений внутри приложения работает и без пушей.

@MainActor
final class PushCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushCenter()

    private(set) var token: String?
    private var onToken: ((String) -> Void)?
    private var onTap: ((String) -> Void)?
    private var pendingTap: String?

    /// Debug-сборки получают токены «песочницы» APNs, сборки для App Store и TestFlight — рабочие.
    static var isSandbox: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    func setHandlers(token: @escaping (String) -> Void, tap: @escaping (String) -> Void) {
        onToken = token
        onTap = tap
        if let t = self.token { token(t) }
        if let p = pendingTap {
            pendingTap = nil
            tap(p)
        }
    }

    /// Системный запрос разрешения. iOS покажет его только один раз — дальше просто вернёт ответ.
    @discardableResult
    func requestAuthorization() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
        return granted
    }

    /// При каждом запуске: если разрешение уже есть — обновить токен (Apple может его сменить).
    func registerIfAuthorized() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        if s.authorizationStatus == .authorized || s.authorizationStatus == .provisional {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func clearBadge() {
        UNUserNotificationCenter.current().setBadgeCount(0)
    }

    fileprivate func received(token: String) {
        self.token = token
        onToken?(token)
    }

    fileprivate func tapped(_ target: String) {
        if let onTap { onTap(target) } else { pendingTap = target }   // приложение ещё запускается
    }

    // Пуш пришёл, когда приложение открыто, — показываем баннер.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    // Нажатие на пуш — открыть нужный экран.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let target = response.notification.request.content.userInfo["target"] as? String ?? "home"
        await MainActor.run { PushCenter.shared.tapped(target) }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = PushCenter.shared
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        PushCenter.shared.received(token: hex)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Пуши недоступны: \(error.localizedDescription)")
    }
}
