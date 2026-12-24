package com.usesense.flutter

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.PluginRegistry
import com.usesense.sdk.UseSense
import com.usesense.sdk.UseSenseCallback
import com.usesense.sdk.UseSenseConfig
import com.usesense.sdk.UseSenseResult
import com.usesense.sdk.UseSenseError
import com.usesense.sdk.UseSenseEvent
import com.usesense.sdk.BrandingConfig
import com.usesense.sdk.EventType
import com.usesense.sdk.SessionType
import com.usesense.sdk.UseSenseEnvironment
import com.usesense.sdk.VerificationRequest
import com.usesense.sdk.flows.FlowAppearance
import com.usesense.sdk.flows.FlowCopy
import org.json.JSONObject

/**
 * Flutter plugin that bridges Dart calls to the UseSense Android SDK.
 *
 * Implements [UseSenseHostApi] (Pigeon-generated) for Dart → Native calls and
 * uses [UseSenseFlutterApi] (Pigeon-generated) for Native → Dart callbacks.
 */
class UseSenseFlutterPlugin : FlutterPlugin, ActivityAware, UseSenseHostApi {

    private var context: Context? = null
    private var activity: Activity? = null
    private var flutterApi: UseSenseFlutterApi? = null
    private var eventUnsubscribe: (() -> Unit)? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var v4Channel: MethodChannel? = null
    private var flowsChannel: MethodChannel? = null
    private var deviceCheckChannel: MethodChannel? = null
    private var deviceCheckBridge: UseSenseDeviceCheckBridge? = null
    private var flowsBridge: UseSenseFlowsBridge? = null
    private var addressChannel: MethodChannel? = null
    private var addressBridge: UseSenseAddressBridge? = null
    private var activityBinding: ActivityPluginBinding? = null
    private val newIntentListener = PluginRegistry.NewIntentListener { intent ->
        addressBridge?.onNewIntent(intent)
        false
    }

    private fun handleV4Call(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startV4Verification" -> {
                val currentActivity = activity ?: return result.error(
                    "NO_ACTIVITY", "No current activity", null
                )
                val args = call.arguments as? Map<*, *> ?: return result.error(
                    "INVALID_REQUEST", "Missing arguments", null
                )
                val request = com.usesense.sdk.api.V4VerificationRequest(
                    sessionId = args["sessionId"] as? String ?: return result.error(
                        "INVALID_REQUEST", "sessionId is required", null
                    ),
                    sessionToken = args["sessionToken"] as? String ?: return result.error(
                        "INVALID_REQUEST", "sessionToken is required", null
                    ),
                    nonce = args["nonce"] as? String ?: return result.error(
                        "INVALID_REQUEST", "nonce is required", null
                    ),
                    apiBaseUrl = args["apiBaseUrl"] as? String ?: return result.error(
                        "INVALID_REQUEST", "apiBaseUrl is required", null
                    ),
                    environment = args["environment"] as? String ?: "production",
                    displayName = args["displayName"] as? String,
                    brandPrimaryColor = (args["brandPrimaryColor"] as? String)?.let {
                        runCatching { android.graphics.Color.parseColor(it) }.getOrNull()
                    }
                )
                UseSense.startV4Verification(currentActivity, request, object : com.usesense.sdk.api.V4VerificationCallback {
                    override fun onComplete(verdict: com.usesense.sdk.api.V4Verdict) {
                        val map = mapOf(
                            "session_id" to verdict.sessionId,
                            "verdict" to verdict.verdict.name.lowercase(),
                            "confidence" to verdict.confidence.name.lowercase(),
                            "assurance_level_achieved" to verdict.assuranceLevelAchieved,
                            "capture_channel" to "flutter",
                            "match_sense_embedding_id" to verdict.matchSenseEmbeddingId,
                            "timestamp" to verdict.timestamp
                        )
                        mainHandler.post { result.success(map) }
                    }
                    override fun onFailure(error: Throwable) {
                        mainHandler.post {
                            result.error("V4_FAILED", error.message ?: "v4 failed", null)
                        }
                    }
                    override fun onPhaseChange(phase: com.usesense.sdk.api.V4Phase) {
                        // No Dart event channel wired for phases in Phase 1.
                    }
                })
            }
            else -> result.notImplemented()
        }
    }

    // -------------------------------------------------------------------------
    // FlutterPlugin
    // -------------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        flutterApi = UseSenseFlutterApi(binding.binaryMessenger)
        UseSenseHostApi.setUp(binding.binaryMessenger, this)

        // F-1: v4 direct method channel. Avoids a mandatory pigeon
        // regeneration step on every v4 contract change.
        v4Channel = MethodChannel(binding.binaryMessenger, "com.usesense.flutter/v4")
        v4Channel?.setMethodCallHandler { call, result -> handleV4Call(call, result) }

        // Slice 5c: Flows runner channel (parallel surface to Sessions, not a
        // replacement). Same sidestepping-pigeon pattern as v4.
        flowsBridge = UseSenseFlowsBridge()
        flowsChannel = MethodChannel(binding.binaryMessenger, "com.usesense.flutter/flows")
        flowsChannel?.setMethodCallHandler { call, result ->
            flowsBridge?.handle(call, result, activity)
        }

        // Headless silent device check for Your KYC (no UI, no activity).
        val dcBridge = UseSenseDeviceCheckBridge { context }
        deviceCheckBridge = dcBridge
        deviceCheckChannel = MethodChannel(binding.binaryMessenger, "com.usesense.flutter/device_check")
        deviceCheckChannel?.setMethodCallHandler { call, result -> dcBridge.handle(call, result) }

        // Human at Address (SDK-40): its own channel, not Pigeon.
        val aBridge = UseSenseAddressBridge({ context }, { activity })
        addressBridge = aBridge
        addressChannel = MethodChannel(binding.binaryMessenger, "com.usesense.flutter/address")
        addressChannel?.setMethodCallHandler { call, result -> aBridge.handle(call, result) }

        // J2: UseSenseView, the capture embedded in a Flutter screen.
        binding.platformViewRegistry.registerViewFactory(
            UseSenseViewFactory.VIEW_TYPE,
            UseSenseViewFactory(binding.binaryMessenger) { activity },
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        UseSenseHostApi.setUp(binding.binaryMessenger, null)
        v4Channel?.setMethodCallHandler(null)
        v4Channel = null
        flowsChannel?.setMethodCallHandler(null)
        flowsChannel = null
        flowsBridge = null
        deviceCheckChannel?.setMethodCallHandler(null)
        deviceCheckChannel = null
        deviceCheckBridge?.disposeAll()
        deviceCheckBridge = null
        addressChannel?.setMethodCallHandler(null)
        addressChannel = null
        addressBridge = null
        eventUnsubscribe?.invoke()
        eventUnsubscribe = null
        flutterApi = null
        context = null
    }

    // -------------------------------------------------------------------------
    // ActivityAware
    // -------------------------------------------------------------------------

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        attachActivity(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        detachActivity()
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        attachActivity(binding)
    }

    override fun onDetachedFromActivity() {
        detachActivity()
    }

    private fun attachActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        // The address module's notification taps can arrive as a new intent.
        binding.addOnNewIntentListener(newIntentListener)
    }

    private fun detachActivity() {
        activityBinding?.removeOnNewIntentListener(newIntentListener)
        activityBinding = null
        activity = null
    }

    // -------------------------------------------------------------------------
    // UseSenseHostApi implementation
    // -------------------------------------------------------------------------

    override fun initialize(
        config: PigeonUseSenseConfig,
        callback: (Result<Unit>) -> Unit,
    ) {
        val ctx = context
        if (ctx == null) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "Android context is not available.", null)))
            return
        }
        try {
            val brandingConfig = config.branding?.let { b ->
                BrandingConfig(
                    displayName = b.displayName,
                    logoUrl = b.logoUrl,
                    primaryColor = b.primaryColor,
                    redirectUrl = b.redirectUrl,
                    buttonRadius = b.buttonRadius?.toInt(),
                    fontFamily = b.fontFamily,
                    // BRAND-v1: the full appearance / copy reach every capture
                    // screen in session mode too. A malformed map is dropped
                    // (inherit) rather than failing initialize.
                    appearance = b.appearance?.let { jsonObjectOf(it) }
                        ?.let { runCatching { FlowAppearance.decode(it) }.getOrNull() },
                    copy = b.copy?.let { jsonObjectOf(it) }
                        ?.let { runCatching { FlowCopy.decode(it) }.getOrNull() },
                )
            }
            val environment = when (config.environment) {
                PigeonUseSenseEnvironment.SANDBOX -> UseSenseEnvironment.SANDBOX
                PigeonUseSenseEnvironment.PRODUCTION -> UseSenseEnvironment.PRODUCTION
                PigeonUseSenseEnvironment.AUTO -> UseSenseEnvironment.AUTO
            }
            // Gateway responsibilities live in the Cloudflare Worker proxy
            // at api.usesense.ai since the v4.0 native SDK rewrite, so
            // there's no `gatewayKey` on the native UseSenseConfig init
            // and the Pigeon interface no longer exposes one either
            // (removed in the 2.0.0 breaking change).
            val nativeConfig = UseSenseConfig(
                apiKey = config.apiKey,
                environment = environment,
                baseUrl = config.baseUrl ?: UseSenseConfig.DEFAULT_BASE_URL,
                branding = brandingConfig,
                googleCloudProjectNumber = config.googleCloudProjectNumber
                    ?: UseSenseConfig.DEFAULT_GOOGLE_CLOUD_PROJECT_NUMBER,
                antispoofOnDeviceEnabled = config.antispoofOnDeviceEnabled,
                liveSenseV4Enabled = config.liveSenseV4Enabled,
            )
            UseSense.initialize(ctx, nativeConfig)

            // Subscribe to native events and forward them to Dart via FlutterApi.
            eventUnsubscribe?.invoke()
            eventUnsubscribe = UseSense.onEvent { event ->
                mainHandler.post {
                    flutterApi?.onEvent(mapEventToPigeon(event)) {}
                }
            }

            callback(Result.success(Unit))
        } catch (e: Exception) {
            callback(Result.failure(FlutterError("invalid_config", e.message, null)))
        }
    }

    override fun startVerification(
        request: PigeonVerificationRequest,
        callback: (Result<PigeonUseSenseResult>) -> Unit,
    ) {
        val currentActivity = activity
        if (currentActivity == null) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "Activity is not available. Ensure the plugin is attached to an Activity.", null)))
            return
        }
        if (!UseSense.isInitialized) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "UseSense SDK is not initialized. Call initialize() first.", null)))
            return
        }

        val sessionType = UseSenseMapping.sessionType(request.sessionType)

        val nativeRequest = VerificationRequest(
            sessionType = sessionType,
            externalUserId = request.externalUserId,
            identityId = request.identityId,
            metadata = request.metadata?.let { map ->
                @Suppress("UNCHECKED_CAST")
                map as Map<String, Any>
            },
        )

        UseSense.startVerification(currentActivity, nativeRequest, resultCallback(callback))
    }

    override fun startVerificationWithToken(
        clientToken: String,
        sessionType: PigeonSessionType,
        callback: (Result<PigeonUseSenseResult>) -> Unit,
    ) {
        val currentActivity = activity
        if (currentActivity == null) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "Activity is not available. Ensure the plugin is attached to an Activity.", null)))
            return
        }
        // initialize() is optional for a token session: the client token
        // authenticates the exchange, so no API key is needed on the device.
        UseSense.startVerificationWithToken(
            currentActivity,
            clientToken,
            UseSenseMapping.sessionType(sessionType),
            resultCallback(callback),
        )
    }

    override fun startRemoteEnrollment(
        remoteEnrollmentId: String,
        callback: (Result<PigeonUseSenseResult>) -> Unit,
    ) {
        val ctx = context
        if (ctx == null) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "Android context is not available.", null)))
            return
        }
        if (!UseSense.isInitialized) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "UseSense SDK is not initialized. Call initialize() first.", null)))
            return
        }

        // The hosted flow reports its outcome through the callback (Android
        // SDK 4.16.0): the decision, an error, or a cancel when the person
        // leaves. Launch from the Activity when there is one so it stacks on
        // the app's task.
        try {
            UseSense.startRemoteEnrollment(activity ?: ctx, remoteEnrollmentId, resultCallback(callback))
        } catch (e: Exception) {
            callback(Result.failure(FlutterError("sdk_error", e.message, null)))
        }
    }

    override fun startRemoteVerification(
        remoteSessionId: String,
        callback: (Result<PigeonUseSenseResult>) -> Unit,
    ) {
        val ctx = context
        if (ctx == null) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "Android context is not available.", null)))
            return
        }
        if (!UseSense.isInitialized) {
            callback(Result.failure(FlutterError("sdk_not_initialized", "UseSense SDK is not initialized. Call initialize() first.", null)))
            return
        }

        try {
            UseSense.startRemoteVerification(activity ?: ctx, remoteSessionId, resultCallback(callback))
        } catch (e: Exception) {
            callback(Result.failure(FlutterError("sdk_error", e.message, null)))
        }
    }

    override fun isInitialized(): Boolean {
        return UseSense.isInitialized
    }

    override fun reset() {
        eventUnsubscribe?.invoke()
        eventUnsubscribe = null
        UseSense.reset()
    }

    // -------------------------------------------------------------------------
    // Private helpers
    // -------------------------------------------------------------------------

    /**
     * The native callback that settles a pigeon start call: the decision, the
     * mapped error, or `session_cancelled` (also sent on the cancelled stream).
     * The SDK calls it once; results go back on the main thread.
     */
    internal fun resultCallback(callback: (Result<PigeonUseSenseResult>) -> Unit): UseSenseCallback =
        object : UseSenseCallback {
            override fun onSuccess(result: UseSenseResult) {
                mainHandler.post { callback(Result.success(UseSenseMapping.result(result))) }
            }

            override fun onError(error: UseSenseError) {
                mainHandler.post { callback(Result.failure(UseSenseMapping.error(error))) }
            }

            override fun onCancelled() {
                mainHandler.post {
                    flutterApi?.onCancelled {}
                    callback(Result.failure(UseSenseMapping.cancelled()))
                }
            }
        }

    @Suppress("REDUNDANT_ELSE_IN_WHEN")
    private fun mapEventToPigeon(event: UseSenseEvent): PigeonUseSenseEvent {
        // UPLOAD_FAILED is matched by name, so this builds against native SDKs
        // with and without the constant (UPLOAD-v1). Any other constant the
        // pinned SDK does not list here arrives as ERROR.
        val pigeonType = if (event.type.name == "UPLOAD_FAILED") {
            PigeonEventType.UPLOAD_FAILED
        } else when (event.type) {
            EventType.SESSION_CREATED -> PigeonEventType.SESSION_CREATED
            EventType.PERMISSIONS_REQUESTED -> PigeonEventType.PERMISSIONS_REQUESTED
            EventType.PERMISSIONS_GRANTED -> PigeonEventType.PERMISSIONS_GRANTED
            EventType.PERMISSIONS_DENIED -> PigeonEventType.PERMISSIONS_DENIED
            EventType.CAPTURE_STARTED -> PigeonEventType.CAPTURE_STARTED
            EventType.FRAME_CAPTURED -> PigeonEventType.FRAME_CAPTURED
            EventType.CAPTURE_COMPLETED -> PigeonEventType.CAPTURE_COMPLETED
            EventType.AUDIO_RECORD_STARTED -> PigeonEventType.AUDIO_RECORD_STARTED
            EventType.AUDIO_RECORD_COMPLETED -> PigeonEventType.AUDIO_RECORD_COMPLETED
            EventType.CHALLENGE_STARTED -> PigeonEventType.CHALLENGE_STARTED
            EventType.CHALLENGE_COMPLETED -> PigeonEventType.CHALLENGE_COMPLETED
            EventType.UPLOAD_STARTED -> PigeonEventType.UPLOAD_STARTED
            EventType.UPLOAD_PROGRESS -> PigeonEventType.UPLOAD_PROGRESS
            EventType.UPLOAD_COMPLETED -> PigeonEventType.UPLOAD_COMPLETED
            EventType.COMPLETE_STARTED -> PigeonEventType.COMPLETE_STARTED
            EventType.DECISION_RECEIVED -> PigeonEventType.DECISION_RECEIVED
            EventType.IMAGE_QUALITY_CHECK -> PigeonEventType.IMAGE_QUALITY_CHECK
            EventType.ERROR -> PigeonEventType.ERROR
            else -> PigeonEventType.ERROR
        }

        // Convert data map values to platform-channel-compatible types.
        val safeData = event.data?.mapValues { (_, v) ->
            when (v) {
                is String, is Int, is Long, is Double, is Boolean -> v
                null -> null
                else -> v.toString()
            }
        }

        return PigeonUseSenseEvent(
            type = pigeonType,
            timestamp = event.timestamp,
            data = safeData,
        )
    }

    /**
     * The pigeon map (camelCase JSON-compatible values, nested maps and lists)
     * as the JSONObject the native decoders read. Null keys are dropped; an
     * unconvertible map yields null, so the field inherits.
     */
    private fun jsonObjectOf(map: Map<String?, Any?>): JSONObject? = runCatching {
        @Suppress("UNCHECKED_CAST")
        JSONObject(map.filterKeys { it != null } as Map<String, Any?>)
    }.getOrNull()
}
