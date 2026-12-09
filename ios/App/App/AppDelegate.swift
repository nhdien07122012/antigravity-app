import SwiftUI
import UIKit
import UserNotifications

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, error in
            if let error = error {
                print("[Notification] Auth error: \(error.localizedDescription)")
            }
        }

        let engine = WorkspaceEngine.shared
        let rootView = LiquidGlassRootView(engine: engine)
        let hostingController = UIHostingController(rootView: rootView)

        let win = UIWindow(frame: UIScreen.main.bounds)
        win.rootViewController = hostingController
        win.makeKeyAndVisible()
        self.window = win
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        WorkspaceEngine.shared.handleAppDidEnterBackground()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        WorkspaceEngine.shared.handleAppWillEnterForeground()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        WorkspaceEngine.shared.handleAppDidBecomeActive()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        WorkspaceEngine.shared.handleAppWillTerminate()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            WorkspaceEngine.shared.selectedTab = .workspace
        }
        completionHandler()
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        return true
    }
}
