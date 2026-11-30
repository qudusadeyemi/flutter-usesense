package com.usesense.flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * MethodChannel bridge for the address module (Human at Address, SDK-40).
 * Channel: `com.usesense.flutter/address`. Pigeon is not involved.
 *
 * Methods: `isAvailable`, `status`, `isActive`, `open`, `stop`, `clear`,
 * `setLinkScheme`, `handleLink`, `handleNotification`. `configure` is not a
 * channel method on purpose: it runs in the host's `Application.onCreate`
 * through [UseSenseFlutterAddress] (SDK-41).
 *
 * Error codes: `address_unavailable` (no address module in this build's
 * native SDK), `no_activity`, `invalid_argument`.
 */
class UseSenseAddressBridge(
    private val context: () -> Context?,
    private val activity: () -> Activity?,
    private val native: AddressNative = addressNative,
) {
    private val mainHandler = Handler(Looper.getMainLooper())

    /** Set by `setLinkScheme`; `handleLink` uses it when the call passes no base URL. */
    @Volatile private var apiBaseUrl: String = DEFAULT_API_BASE_URL

    /** The newest intent delivered to the activity (onNewIntent). */
    @Volatile private var latestIntent: Intent? = null

    /** The last intent a notification was handled for, so each is handled once. */
    @Volatile private var handledIntent: Intent? = null

    fun onNewIntent(intent: Intent) {
        latestIntent = intent
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "isAvailable") {
            result.success(native.available)
            return
        }
        val ctx = context()
        if (!native.available) {
            when (call.method) {
                // Reading never fails: no module means no check on this phone.
                "status" -> result.success(null)
                "isActive" -> result.success(false)
                "open", "stop", "clear", "setLinkScheme", "handleLink", "handleNotification" ->
                    result.error(UNAVAILABLE, "This build's native UseSense SDK has no address module", null)
                else -> result.notImplemented()
            }
            return
        }
        if (ctx == null) {
            result.error("unknown", "The Android context is not available", null)
            return
        }
        when (call.method) {
            "status" -> result.success(native.status(ctx))
            "isActive" -> result.success(native.isActive(ctx))
            "open" -> open(result)
            "stop" -> {
                native.stop(ctx)
                result.success(null)
            }
            "clear" -> {
                native.clear(ctx)
                result.success(null)
            }
            "setLinkScheme" -> {
                val scheme = call.argument<String>("scheme")
                if (scheme.isNullOrBlank()) {
                    result.error("invalid_argument", "scheme is required", null)
                    return
                }
                call.argument<String>("apiBaseUrl")?.takeIf { it.isNotBlank() }?.let { apiBaseUrl = it }
                result.success(native.configure(scheme))
            }
            "handleLink" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("invalid_argument", "url is required", null)
                    return
                }
                val act = activity() ?: return result.error("no_activity", "No current activity to open from", null)
                val base = call.argument<String>("apiBaseUrl")?.takeIf { it.isNotBlank() } ?: apiBaseUrl
                result.success(runCatching { native.handleLink(act, url, base) }.getOrDefault(false))
            }
            "handleNotification" -> {
                val intent = latestIntent ?: activity()?.intent
                if (intent == null || intent === handledIntent) {
                    result.success(false)
                    return
                }
                val handled = native.handleNotification(intent)
                if (handled) handledIntent = intent
                result.success(handled)
            }
            else -> result.notImplemented()
        }
    }

    private fun open(result: MethodChannel.Result) {
        val act = activity() ?: return result.error("no_activity", "No current activity to open from", null)
        var answered = false
        val opened =
            native.open(act) { status ->
                mainHandler.post {
                    if (answered) return@post
                    answered = true
                    result.success(mapOf("opened" to true, "status" to status))
                }
            }
        if (!opened) {
            answered = true
            result.success(mapOf("opened" to false, "status" to null))
        }
    }

    companion object {
        const val UNAVAILABLE = "address_unavailable"
        const val DEFAULT_API_BASE_URL = "https://api.usesense.ai"
    }
}
