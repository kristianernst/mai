import SwiftUI
import UIKit

/// What a long press on the app's icon offers. Kept until the stage is there to do it.
@MainActor
@Observable
final class HomeScreenMenu {
    enum Item: String { case play, talk, dance, icon }

    static let shared = HomeScreenMenu()
    var wanted: Item?

    fileprivate func pick(_ item: UIApplicationShortcutItem) -> Bool {
        wanted = item.type.components(separatedBy: ".").last.flatMap(Item.init)
        return wanted != nil
    }
}

/// SwiftUI doesn't hear about the menu, so a delegate listens for it.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // The app wasn't running.
        if let item = options.shortcutItem { _ = HomeScreenMenu.shared.pick(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem) async -> Bool {
        HomeScreenMenu.shared.pick(item)
    }
}
