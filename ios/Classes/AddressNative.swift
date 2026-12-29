import Foundation
import UIKit
import UserNotifications
import UseSenseSDK
#if USESENSE_ADDRESS
import UseSenseAddress
#endif

/// The plugin's one seam to the native address module (`UseSenseAddress` in
/// UseSenseSDK, Human at Address).
///
/// The module ships in a native SDK release newer than the one this plugin may
/// be pinned to, so the typed calls compile only under `USESENSE_ADDRESS`.
/// The podspec sets that condition when the pinned `UseSenseSDK` carries the
/// module (`address_module_min_ios` in `usesense_flutter.podspec`); without it
/// `available` is false and every call does nothing.
enum AddressNative {
    #if USESENSE_ADDRESS
    static let available = true

    static func configure(
        launchOptions: [UIApplication.LaunchOptionsKey: Any]?,
        deepLinkScheme: String?,
        apiBaseURL: URL,
        accessWiFiInformation: Bool
    ) {
        AddressCheck.configure(
            launchOptions: launchOptions,
            deepLinkScheme: deepLinkScheme,
            apiBaseURL: apiBaseURL,
            accessWiFiInformation: accessWiFiInformation
        )
    }

    /// Passes `apiBaseURL` only when the caller gave one.
    static func setLinkScheme(_ scheme: String, apiBaseURL: URL?) {
        if let apiBaseURL {
            AddressCheck.configure(deepLinkScheme: scheme, apiBaseURL: apiBaseURL)
        } else {
            AddressCheck.configure(deepLinkScheme: scheme)
        }
    }

    static func status() -> [String: Any?]? {
        guard let s = AddressCheck.status() else { return nil }
        return [
            "windowId": s.windowId,
            "claimId": s.claimId,
            "expiresAtMs": s.expiresAt.map { Int64($0.timeIntervalSince1970 * 1000) },
            "route": s.route,
            "health": s.health,
            "collecting": s.isCollecting,
            "notWorkingReason": s.notWorkingReason,
        ]
    }

    static func open(from presenter: UIViewController, completion: @escaping () -> Void) {
        AddressCheck.open(from: presenter, completion: completion)
    }

    static func handle(url: URL) -> Bool {
        AddressCheck.handle(url: url)
    }

    static func handle(notificationResponse: UNNotificationResponse) -> Bool {
        AddressCheck.handle(notificationResponse: notificationResponse)
    }

    /// nil on success, else the native error's wire code and message.
    static func stop(completion: @escaping ((code: String, message: String)?) -> Void) {
        AddressCheck.stop { result in
            switch result {
            case .success: completion(nil)
            case .failure(let e): completion((e.code.rawValue, e.message))
            }
        }
    }

    static func clear(completion: @escaping () -> Void) {
        AddressCheck.clear(completion: completion)
    }

    /// `awaiting_observation` for a run handed back after the observation setup.
    static func pendingReason(_ result: FlowRunResult) -> String? {
        result.awaitingObservation ? "awaiting_observation" : nil
    }
    #else
    static let available = false

    private static var warned = false

    static func configure(
        launchOptions: [UIApplication.LaunchOptionsKey: Any]?,
        deepLinkScheme: String?,
        apiBaseURL: URL,
        accessWiFiInformation: Bool
    ) {
        if !warned {
            warned = true
            NSLog("[UseSenseAddress] This build's native UseSense SDK has no address module; UseSenseAddress calls do nothing.")
        }
    }

    static func setLinkScheme(_ scheme: String, apiBaseURL: URL?) {}
    static func status() -> [String: Any?]? { nil }
    static func open(from presenter: UIViewController, completion: @escaping () -> Void) { completion() }
    static func handle(url: URL) -> Bool { false }
    static func handle(notificationResponse: UNNotificationResponse) -> Bool { false }
    static func stop(completion: @escaping ((code: String, message: String)?) -> Void) { completion(nil) }
    static func clear(completion: @escaping () -> Void) { completion() }
    static func pendingReason(_ result: FlowRunResult) -> String? { nil }
    #endif
}
