import Flutter
import UIKit
import UserNotifications

/// MethodChannel bridge for the address module (Human at Address, SDK-40).
/// Channel: `com.usesense.flutter/address`. Pigeon is not involved.
///
/// Methods: `isAvailable`, `status`, `isActive`, `open`, `stop`, `clear`,
/// `setLinkScheme`, `handleLink`, `handleNotification`. `configure` is not a
/// channel method on purpose: it runs in the host's AppDelegate through
/// `UseSenseFlutterAddress` (SDK-41).
///
/// Without the address module in this build's native SDK every call is a
/// no-op: false, nil, or `opened: false`, never an error.
///
/// Error codes: `no_activity`, `invalid_argument`, and the native FlowError
/// code when `stop` could not reach the server.
final class UseSenseAddressBridge: NSObject {
    /// A tap on one of the module's notifications (or a reminder link) that
    /// could not open the screen yet (no view controller);
    /// `handleNotification` opens it.
    private var pendingOpen = false

    func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        if call.method == "isAvailable" {
            result(AddressNative.available)
            return
        }
        guard AddressNative.available else {
            // No module means no check on this phone: answer as if none runs.
            switch call.method {
            case "status", "stop", "clear": result(nil)
            case "isActive", "setLinkScheme", "handleLink", "handleNotification": result(false)
            case "open": result(["opened": false, "status": nil] as [String: Any?])
            default: result(FlutterMethodNotImplemented)
            }
            return
        }
        switch call.method {
        case "status":
            result(AddressNative.status())
        case "isActive":
            result(AddressNative.status() != nil)
        case "open":
            open(result: result)
        case "stop":
            AddressNative.stop { failure in
                DispatchQueue.main.async {
                    if let failure {
                        result(FlutterError(code: failure.code, message: failure.message, details: nil))
                    } else {
                        result(nil)
                    }
                }
            }
        case "clear":
            AddressNative.clear { DispatchQueue.main.async { result(nil) } }
        case "setLinkScheme":
            guard let scheme = args["scheme"] as? String, !scheme.isEmpty else {
                result(FlutterError(code: "invalid_argument", message: "scheme is required", details: nil))
                return
            }
            // Only a base URL the caller gave is passed on.
            let base = (args["apiBaseUrl"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            // iOS reports no verdict: a refused scheme is logged by the SDK.
            AddressNative.setLinkScheme(scheme, apiBaseURL: base)
            result(true)
        case "handleLink":
            guard let string = args["url"] as? String, let url = URL(string: string) else {
                result(FlutterError(code: "invalid_argument", message: "url is not a URL", details: nil))
                return
            }
            // iOS takes the API from configure / setLinkScheme, not per link.
            // The native call takes the link in the background; open the
            // progress screen as Android does.
            guard AddressNative.handle(url: url) else {
                result(false)
                return
            }
            presentOrDefer()
            result(true)
        case "handleNotification":
            guard pendingOpen else {
                result(false)
                return
            }
            guard let presenter = UseSensePresenter.topViewController() else {
                result(FlutterError(code: "no_activity", message: "No view controller to present from", details: nil))
                return
            }
            pendingOpen = false
            AddressNative.open(from: presenter) {}
            result(true)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    /// From the plugin's `UNUserNotificationCenterDelegate` hook. True when
    /// the tap was the module's: the progress screen opens now, or on the next
    /// `handleNotification` when no view controller is up yet.
    func didReceive(notificationResponse response: UNNotificationResponse) -> Bool {
        guard AddressNative.available, AddressNative.handle(notificationResponse: response) else { return false }
        presentOrDefer()
        return true
    }

    /// Opens the progress screen now, or on the next `handleNotification`
    /// when no view controller is up yet.
    private func presentOrDefer() {
        if let presenter = UseSensePresenter.topViewController() {
            AddressNative.open(from: presenter) {}
        } else {
            pendingOpen = true
        }
    }

    private func open(result: @escaping FlutterResult) {
        guard AddressNative.status() != nil else {
            result(["opened": false, "status": nil] as [String: Any?])
            return
        }
        guard let presenter = UseSensePresenter.topViewController() else {
            result(FlutterError(code: "no_activity", message: "No view controller to present from", details: nil))
            return
        }
        AddressNative.open(from: presenter) {
            DispatchQueue.main.async {
                result(["opened": true, "status": AddressNative.status() as Any] as [String: Any?])
            }
        }
    }
}
