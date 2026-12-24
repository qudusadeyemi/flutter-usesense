import Flutter
import UIKit
import UserNotifications
import UseSenseSDK

/// Flutter plugin that bridges Dart calls to the UseSense iOS SDK.
///
/// Implements `UseSenseHostApi` (Pigeon-generated) for Dart → Native calls and
/// uses `UseSenseFlutterApiImpl` (Pigeon-generated) for Native → Dart callbacks.
public class UseSenseFlutterPlugin: NSObject, FlutterPlugin, UseSenseHostApi {

    private var flutterApi: UseSenseFlutterApiImpl?
    private var eventUnsubscribe: (() -> Void)?
    private var client: UseSense?
    private var nativeConfig: UseSenseConfig?

    // Slice 5c: Flows runner bridge (parallel surface to Sessions).
    private var flowsChannel: FlutterMethodChannel?
    private var flowsBridge: UseSenseFlowsBridge?

    // Headless silent device check for Your KYC (no UI).
    private var deviceCheckChannel: FlutterMethodChannel?
    private var deviceCheckBridge: UseSenseDeviceCheckBridge?

    // Human at Address (SDK-40): its own channel, not Pigeon.
    private var addressChannel: FlutterMethodChannel?
    private var addressBridge: UseSenseAddressBridge?

    // MARK: - FlutterPlugin

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = UseSenseFlutterPlugin()
        instance.flutterApi = UseSenseFlutterApiImpl(binaryMessenger: registrar.messenger())
        UseSenseHostApiSetup(registrar.messenger(), instance)

        // F-1: v4 uses a direct MethodChannel (sidestepping pigeon regen).
        let v4Channel = FlutterMethodChannel(
            name: "com.usesense.flutter/v4",
            binaryMessenger: registrar.messenger()
        )
        v4Channel.setMethodCallHandler { [weak instance] call, result in
            instance?.handleV4Call(call: call, result: result)
        }
        instance.v4Channel = v4Channel

        // Slice 5c: Flows runner channel (parallel surface to Sessions, not a
        // replacement). Same sidestepping-pigeon pattern as v4.
        let flowsBridge = UseSenseFlowsBridge(registrar: registrar)
        instance.flowsBridge = flowsBridge
        let flowsChannel = FlutterMethodChannel(
            name: "com.usesense.flutter/flows",
            binaryMessenger: registrar.messenger()
        )
        flowsChannel.setMethodCallHandler { call, result in
            flowsBridge.handle(call: call, result: result)
        }
        instance.flowsChannel = flowsChannel

        let deviceCheckBridge = UseSenseDeviceCheckBridge()
        instance.deviceCheckBridge = deviceCheckBridge
        let deviceCheckChannel = FlutterMethodChannel(
            name: "com.usesense.flutter/device_check",
            binaryMessenger: registrar.messenger()
        )
        deviceCheckChannel.setMethodCallHandler { call, result in
            deviceCheckBridge.handle(call: call, result: result)
        }
        instance.deviceCheckChannel = deviceCheckChannel

        let addressBridge = UseSenseAddressBridge()
        instance.addressBridge = addressBridge
        let addressChannel = FlutterMethodChannel(
            name: "com.usesense.flutter/address",
            binaryMessenger: registrar.messenger()
        )
        addressChannel.setMethodCallHandler { call, result in
            addressBridge.handle(call: call, result: result)
        }
        instance.addressChannel = addressChannel
        // Taps on the address module's notifications reach plugins when the
        // AppDelegate (FlutterAppDelegate) is the UNUserNotificationCenter
        // delegate.
        registrar.addApplicationDelegate(instance)

        // J2: UseSenseView, the capture embedded in a Flutter screen.
        registrar.register(
            UseSenseViewFactory(messenger: registrar.messenger(), plugin: instance),
            withId: UseSenseViewFactory.viewType
        )
    }

    // MARK: - UNUserNotificationCenterDelegate (forwarded by FlutterAppDelegate)

    /// Takes only the address module's own notifications; anyone else's is
    /// left to the app and other plugins (the completion handler is theirs).
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        guard addressBridge?.didReceive(notificationResponse: response) == true else { return }
        completionHandler()
    }

    private var v4Channel: FlutterMethodChannel?
    private var v4Delegate: V4FlutterBridgeDelegate?

    private func handleV4Call(call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startV4Verification":
            guard let args = call.arguments as? [String: Any?],
                  let sessionIdStr = args["sessionId"] as? String,
                  let sessionId = UUID(uuidString: sessionIdStr),
                  let sessionToken = args["sessionToken"] as? String,
                  let nonce = args["nonce"] as? String,
                  let apiBaseStr = args["apiBaseUrl"] as? String,
                  let apiBaseURL = URL(string: apiBaseStr) else {
                result(FlutterError(code: "INVALID_REQUEST",
                                    message: "sessionId, sessionToken, nonce, apiBaseUrl required",
                                    details: nil))
                return
            }
            let environment = (args["environment"] as? String) ?? "production"
            let displayName = args["displayName"] as? String
            let client = self.client ?? UseSense(config: UseSenseConfig(
                apiEndpoint: apiBaseStr, apiKey: "v4-bridge", environment: .production, branding: nil
            ))
            let config = LiveSenseV4Config(
                sessionId: sessionId,
                sessionToken: sessionToken,
                nonce: nonce,
                apiBaseURL: apiBaseURL,
                environment: environment,
                brandPrimaryColor: nil,
                displayName: displayName
            )
            let delegate = V4FlutterBridgeDelegate(result: result)
            let session = client.startV4Session(config: config, delegate: delegate)
            delegate.retain(session)
            do {
                try session.start()
            } catch {
                result(FlutterError(code: "V4_FAILED",
                                    message: error.localizedDescription,
                                    details: nil))
            }
            v4Delegate = delegate
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - UseSenseHostApi

    func initialize(config: PigeonUseSenseConfig, completion: @escaping (Result<Void, Error>) -> Void) {
        let environment: Environment
        switch config.environment {
        case .sandbox:
            environment = .sandbox
        case .production:
            environment = .production
        case .auto:
            environment = .auto
        }

        var brandingConfig: BrandingConfig? = nil
        if let b = config.branding {
            // Unset stays unset (nil), so a dashboard colour or radius is not
            // beaten by a filled-in default. BRAND-v1: the full appearance /
            // copy reach every capture screen in session mode too; a malformed
            // map decodes to nil (inherit) rather than failing initialize.
            brandingConfig = BrandingConfig(
                logoUrl: b.logoUrl,
                primaryColor: b.primaryColor,
                buttonRadius: b.buttonRadius.map { CGFloat($0) },
                fontFamily: b.fontFamily,
                appearance: Self.jsonObject(b.appearance).flatMap(FlowAppearance.decodeFromJSONObject),
                copy: Self.jsonObject(b.copy).flatMap(FlowCopy.decodeFromJSONObject)
            )
        }

        // Gateway responsibilities live in the Cloudflare Worker proxy
        // at api.usesense.ai since the v4.0 native SDK rewrite, so
        // there's no `gatewayKey` on the native UseSenseConfig init and
        // the Pigeon interface no longer exposes one either (removed
        // in the 2.0.0 breaking change).
        // v4.2/v4: Thread feature flags through to the native SDK.
        let sdkOptions = SDKOptions(
            antispoofOnDeviceEnabled: config.antispoofOnDeviceEnabled,
            liveSenseV4Enabled: config.liveSenseV4Enabled
        )

        let sdkConfig = UseSenseConfig(
            apiEndpoint: config.baseUrl ?? UseSenseConfig.defaultEndpoint,
            apiKey: config.apiKey,
            environment: environment,
            branding: brandingConfig,
            options: sdkOptions
        )

        nativeConfig = sdkConfig
        client = UseSense(config: sdkConfig)

        // Subscribe to native events and forward to Dart.
        eventUnsubscribe?()
        eventUnsubscribe = client?.onEvent { [weak self] event in
            DispatchQueue.main.async {
                self?.forwardEvent(event)
            }
        }

        completion(.success(()))
    }

    func startVerification(request: PigeonVerificationRequest, completion: @escaping (Result<PigeonUseSenseResult, Error>) -> Void) {
        guard let client = client else {
            completion(.failure(PigeonError(
                code: "sdk_not_initialized",
                message: "UseSense SDK is not initialized. Call initialize() first.",
                details: nil
            )))
            return
        }

        guard let rootVC = UseSensePresenter.topViewController() else {
            completion(.failure(PigeonError(
                code: "sdk_not_initialized",
                message: "Root view controller is not available.",
                details: nil
            )))
            return
        }

        let sessionType: SessionType
        switch request.sessionType {
        case .enrollment:
            sessionType = .enrollment
        case .authentication:
            sessionType = .authentication
        case .liveness:
            sessionType = .liveness
        }

        let nativeRequest = VerificationRequest(
            sessionType: sessionType,
            externalUserId: request.externalUserId,
            identityId: request.identityId,
            metadata: request.metadata?.mapValues { AnyCodableValue.string($0) }
        )

        let session = client.startVerification(request: nativeRequest)
        present(session: session, on: rootVC, completion: completion)
    }

    func startVerificationWithToken(clientToken: String, sessionType: PigeonSessionType, completion: @escaping (Result<PigeonUseSenseResult, Error>) -> Void) {
        let token = clientToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            completion(.failure(PigeonError(
                code: "invalid_config",
                message: "clientToken must not be blank.",
                details: nil
            )))
            return
        }
        guard let rootVC = UseSensePresenter.topViewController() else {
            completion(.failure(PigeonError(
                code: "sdk_not_initialized",
                message: "Root view controller is not available.",
                details: nil
            )))
            return
        }
        // initialize() is optional for a token session: the client token
        // authenticates exchange-token, so no API key is needed on the device.
        let session = tokenClient().createSessionWithToken(
            clientToken: token,
            sessionType: Self.nativeSessionType(sessionType)
        )
        present(session: session, on: rootVC, completion: completion)
    }

    /// The client a token session runs on: initialize()'s (its endpoint,
    /// environment and branding), else the defaults with no key.
    func tokenClient() -> UseSense {
        client ?? UseSense(config: UseSenseConfig(apiKey: ""))
    }

    /// The client an API-key session runs on, or nil before initialize().
    var apiKeyClient: UseSense? { client }

    static func nativeSessionType(_ type: PigeonSessionType) -> SessionType {
        switch type {
        case .enrollment: return .enrollment
        case .authentication: return .authentication
        case .liveness: return .liveness
        }
    }

    /// Present the SDK's camera UI full screen and settle the pigeon call once.
    private func present(
        session: UseSenseSession,
        on rootVC: UIViewController,
        completion: @escaping (Result<PigeonUseSenseResult, Error>) -> Void
    ) {
        let vc = UseSenseViewController(session: session) { [weak self] result in
            DispatchQueue.main.async {
                rootVC.dismiss(animated: true)
                switch result {
                case .success(let decision):
                    completion(.success(Self.pigeonResult(decision)))
                case .failure(let error):
                    if error.code == .userCancelled {
                        self?.flutterApi?.onCancelled { _ in }
                    }
                    completion(.failure(Self.mapError(error)))
                }
            }
        }

        vc.modalPresentationStyle = .fullScreen
        rootVC.present(vc, animated: true)
    }

    static func pigeonResult(_ decision: RedactedDecisionObject) -> PigeonUseSenseResult {
        PigeonUseSenseResult(
            sessionId: decision.sessionId,
            sessionType: decision.sessionType,
            identityId: decision.identityId,
            decision: decision.decision,
            timestamp: decision.timestamp
        )
    }

    func startRemoteEnrollment(remoteEnrollmentId: String, completion: @escaping (Result<PigeonUseSenseResult, Error>) -> Void) {
        guard let nativeConfig = nativeConfig else {
            completion(.failure(PigeonError(
                code: "sdk_not_initialized",
                message: "UseSense SDK is not initialized. Call initialize() first.",
                details: nil
            )))
            return
        }

        guard let rootVC = UseSensePresenter.topViewController() else {
            completion(.failure(PigeonError(
                code: "sdk_not_initialized",
                message: "Root view controller is not available.",
                details: nil
            )))
            return
        }

        let vc = HostedEnrollmentViewController(
            enrollmentId: remoteEnrollmentId,
            config: nativeConfig
        ) { [weak self] result in
            DispatchQueue.main.async {
                rootVC.dismiss(animated: true)
                switch result {
                case .success(let decision):
                    // HostedEnrollmentViewController returns a decision string.
                    completion(.success(PigeonUseSenseResult(
                        sessionId: remoteEnrollmentId,
                        sessionType: "enrollment",
                        identityId: nil,
                        decision: decision,
                        timestamp: ISO8601DateFormatter().string(from: Date())
                    )))
                case .failure(let error):
                    completion(.failure(Self.mapError(error)))
                }
            }
        }

        vc.modalPresentationStyle = .fullScreen
        rootVC.present(vc, animated: true)
    }

    func startRemoteVerification(remoteSessionId: String, completion: @escaping (Result<PigeonUseSenseResult, Error>) -> Void) {
        guard let nativeConfig = nativeConfig else {
            completion(.failure(PigeonError(
                code: "sdk_not_initialized",
                message: "UseSense SDK is not initialized. Call initialize() first.",
                details: nil
            )))
            return
        }

        guard let rootVC = UseSensePresenter.topViewController() else {
            completion(.failure(PigeonError(
                code: "sdk_not_initialized",
                message: "Root view controller is not available.",
                details: nil
            )))
            return
        }

        let vc = HostedVerificationViewController(
            remoteSessionId: remoteSessionId,
            config: nativeConfig
        ) { [weak self] result in
            DispatchQueue.main.async {
                rootVC.dismiss(animated: true)
                switch result {
                case .success(let decision):
                    completion(.success(PigeonUseSenseResult(
                        sessionId: remoteSessionId,
                        sessionType: "authentication",
                        identityId: nil,
                        decision: decision,
                        timestamp: ISO8601DateFormatter().string(from: Date())
                    )))
                case .failure(let error):
                    completion(.failure(Self.mapError(error)))
                }
            }
        }

        vc.modalPresentationStyle = .fullScreen
        rootVC.present(vc, animated: true)
    }

    func isInitialized() throws -> Bool {
        return client != nil
    }

    func reset() throws {
        eventUnsubscribe?()
        eventUnsubscribe = nil
        client?.reset()
        client = nil
        nativeConfig = nil
    }

    // MARK: - Private helpers

    private func forwardEvent(_ event: UseSenseEvent) {
        let pigeonType: PigeonEventType
        switch event.type {
        case .sessionCreated: pigeonType = .sessionCreated
        case .permissionsRequested: pigeonType = .permissionsRequested
        case .permissionsGranted: pigeonType = .permissionsGranted
        case .permissionsDenied: pigeonType = .permissionsDenied
        case .captureStarted: pigeonType = .captureStarted
        case .frameCaptured: pigeonType = .frameCaptured
        case .captureCompleted: pigeonType = .captureCompleted
        case .audioRecordStarted: pigeonType = .audioRecordStarted
        case .audioRecordCompleted: pigeonType = .audioRecordCompleted
        case .challengeStarted: pigeonType = .challengeStarted
        case .challengeCompleted: pigeonType = .challengeCompleted
        case .uploadStarted: pigeonType = .uploadStarted
        case .uploadProgress: pigeonType = .uploadProgress
        case .uploadCompleted: pigeonType = .uploadCompleted
        case .completeStarted: pigeonType = .completeStarted
        case .decisionReceived: pigeonType = .decisionReceived
        case .imageQualityCheck: pigeonType = .imageQualityCheck
        case .error: pigeonType = .error
        // UPLOAD_FAILED is matched by its raw value, so this builds against
        // native SDKs with and without the case (UPLOAD-v1).
        @unknown default:
            pigeonType = event.type.rawValue == "upload_failed" ? .uploadFailed : .error
        }

        // iOS SDK event.data is [String: String]?, already safe for platform channels.
        // Per-item upload fields (item_id, kind, bytes_sent, bytes_total,
        // percent, reason, retryable) arrive as strings and are parsed in Dart.
        let safeData: [String: Any?]? = event.data?.mapValues { $0 as Any? }

        let pigeonEvent = PigeonUseSenseEvent(
            type: pigeonType,
            timestamp: Int64(event.timestamp.timeIntervalSince1970 * 1000),
            data: safeData
        )
        flutterApi?.onEvent(event: pigeonEvent) { _ in }
    }

    static func mapError(_ error: UseSenseError) -> PigeonError {
        if error.code == .userCancelled {
            return PigeonError(
                code: "session_cancelled",
                message: "User cancelled the verification session.",
                details: nil
            )
        }
        return PigeonError(code: errorCode(error), message: error.message, details: error.details)
    }

    /// The Flutter error code for [error] (the strings UseSenseError.codeFromString reads).
    static func errorCode(_ error: UseSenseError) -> String {
        let code: String
        switch error.code {
        case .cameraUnavailable: code = "camera_unavailable"
        case .cameraPermissionDenied: code = "camera_permission_denied"
        case .micPermissionDenied: code = "microphone_permission_denied"
        case .networkError: code = "network_error"
        case .networkTimeout: code = "network_timeout"
        case .sessionExpired: code = "session_expired"
        case .uploadFailed: code = "upload_failed"
        case .captureFailed: code = "capture_failed"
        case .encodingFailed: code = "encoding_failed"
        case .invalidConfig: code = "invalid_config"
        case .quotaExceeded: code = "quota_exceeded"
        case .userCancelled: code = "session_cancelled"
        case .unauthorized: code = "unauthorized"
        case .invalidToken: code = "invalid_token"
        case .sessionNotFound: code = "session_not_found"
        case .identityNotFound: code = "identity_not_found"
        case .invalidRequest: code = "invalid_request"
        case .faceNotDetected: code = "face_not_detected"
        case .lowLight: code = "low_light"
        case .timeout: code = "session_timeout"
        case .serverError: code = "server_error"
        case .serviceUnavailable: code = "service_unavailable"
        // v4.x-era error codes. These didn't exist in the v1.x SDK, so
        // the mapping was added when the native dep was bumped to
        // UseSenseSDK ~> 4.2.
        case .tokenExpired: code = "token_expired"
        case .tokenAlreadyUsed: code = "token_already_used"
        case .insufficientCredits: code = "insufficient_credits"
        case .nonceMismatch: code = "nonce_mismatch"
        case .unknownError: code = "sdk_error"
        @unknown default: code = "sdk_error"
        }
        return code
    }

    /// The pigeon map (camelCase JSON-compatible values) as the JSON object the
    /// native decoders read. Nil keys and nil values are dropped.
    private static func jsonObject(_ map: [String?: Any?]?) -> [String: Any]? {
        guard let map = map else { return nil }
        var out: [String: Any] = [:]
        for (key, value) in map {
            guard let key = key, let value = value, !(value is NSNull) else { continue }
            out[key] = value
        }
        return out.isEmpty ? nil : out
    }
}
