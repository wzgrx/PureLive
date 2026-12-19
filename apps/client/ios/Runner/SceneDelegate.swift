import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    for context in connectionOptions.urlContexts {
      _ = (UIApplication.shared.delegate as? AppDelegate)?.receiveShare(context.url)
    }
    if let item = connectionOptions.shortcutItem {
      _ = (UIApplication.shared.delegate as? AppDelegate)?.homeAction(item)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    let host = UIApplication.shared.delegate as? AppDelegate
    let other = contexts.filter { host?.receiveShare($0.url) != true }
    if !other.isEmpty { super.scene(scene, openURLContexts: Set(other)) }
  }

  override func windowScene(_ windowScene: UIWindowScene,
                            performActionFor shortcutItem: UIApplicationShortcutItem,
                            completionHandler: @escaping (Bool) -> Void) {
    completionHandler((UIApplication.shared.delegate as? AppDelegate)?.homeAction(shortcutItem) ?? false)
  }
}
