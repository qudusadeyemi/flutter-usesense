import Foundation
import UIKit

/// The launch call of the address module for Flutter apps (HaA SDK-41).
///
/// Call it in your AppDelegate's `application(_:didFinishLaunchingWithOptions:)`,
/// on the main thread, before returning, so iOS can relaunch your app in the
/// background for location events and background tasks:
///
/// ```swift
/// import usesense_flutter
///
/// override func application(_ application: UIApplication,
///                           didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
///     UseSenseFlutterAddress.configure(launchOptions: launchOptions, deepLinkScheme: "acmebank")
///     GeneratedPluginRegistrant.register(with: self)
///     return super.application(application, didFinishLaunchingWithOptions: launchOptions)
/// }
/// ```
///
/// It forwards to the native `UseSenseAddress.configure(launchOptions:deepLinkScheme:apiBaseURL:accessWiFiInformation:)`
/// (you may call that directly after `import UseSenseSDK`). It never throws,
/// and does nothing when the native SDK has no address module.
@objc(UseSenseFlutterAddress)
public final class UseSenseFlutterAddress: NSObject {
    /// True when this build's native SDK carries the address module.
    @objc public static var isAvailable: Bool { AddressNative.available }

    /// - Parameters:
    ///   - deepLinkScheme: your organisation's scheme for reminder links (the
    ///     `deep_link_scheme` set in the dashboard), registered as a URL type.
    ///   - apiBaseURL: the API the module talks to (default production).
    ///   - accessWiFiInformation: true only when your app holds the Access
    ///     Wi-Fi Information entitlement.
    @objc public static func configure(
        launchOptions: [UIApplication.LaunchOptionsKey: Any]?,
        deepLinkScheme: String? = nil,
        apiBaseURL: URL = URL(string: "https://api.usesense.ai")!,
        accessWiFiInformation: Bool = false
    ) {
        AddressNative.configure(
            launchOptions: launchOptions,
            deepLinkScheme: deepLinkScheme,
            apiBaseURL: apiBaseURL,
            accessWiFiInformation: accessWiFiInformation
        )
    }
}
