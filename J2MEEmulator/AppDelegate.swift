//
//  AppDelegate.swift
//  J2MEEmulator
//
//  Clean lifecycle management matching J2me.iOS.AppDelegate:
//  - Pure audio background keepalive via DecadeBackgroundKeeper
//  - Keeps orientation forwarding intact
//

import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        DecadeBackgroundKeeper.shared.onSceneDidEnterBackground()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        DecadeBackgroundKeeper.shared.foreground()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        DecadeBackgroundKeeper.shared.stop()
    }

    // Allow GameViewController to rotate freely while keeping list/config screens portrait
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        var topVC = window?.rootViewController
        while let presented = topVC?.presentedViewController {
            if presented is UIAlertController { break }
            topVC = presented
        }
        return topVC?.supportedInterfaceOrientations ?? .portrait
    }

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {
    }
}
