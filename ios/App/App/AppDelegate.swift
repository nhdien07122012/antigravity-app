import SwiftUI
import UIKit
import UserNotifications
import BackgroundTasks

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: WorkspaceEngine.bgRefreshIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                WorkspaceEngine.shared.handleBackgroundRefresh(task: refreshTask)
            }
        }

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, error in
            if let error = error {
                print("[Notification] Auth error: \(error.localizedDescription)")
            }
            Task { @MainActor in
                WorkspaceEngine.shared.refreshNotificationAuthStatus()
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
        let wsId = response.notification.request.content.userInfo["workspaceId"] as? String
        Task { @MainActor in
            if let wsId, !wsId.isEmpty {
                WorkspaceEngine.shared.switchWorkspace(to: wsId, jumpToWorkspaceTab: true)
            } else {
                WorkspaceEngine.shared.selectedTab = .workspace
            }
        }
        completionHandler()
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        return true
    }
}
