import Flutter
import UIKit
import FirebaseCore
import FirebaseAuth

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if FirebaseApp.app() != nil, Auth.auth().canHandle(url) {
      return true
    }
    if Self.isFirebaseAuthCallbackUrl(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  private static func isFirebaseAuthCallbackUrl(_ url: URL) -> Bool {
    let scheme = url.scheme?.lowercased() ?? ""
    let host = url.host?.lowercased() ?? ""
    let path = url.path.lowercased()
    if host == "firebaseauth" ||
      path.contains("firebaseauth/link") ||
      path.contains("/__/auth/callback") ||
      path.contains("/__/auth/handler") {
      return true
    }
    return scheme.hasPrefix("app-1-") &&
      url.absoluteString.lowercased().contains("firebaseauth")
  }
}
