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
 * Without the address module in this build's native SDK every call is a
 * no-op: false, null, or `opened: false`, never an error.
 *
 * Error codes: `no_activity`, `invalid_argument`.
 */
internal class UseSenseAddressBridge(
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

    /** The `open` call still waiting for its screen to close. Main thread only. */
    private var pendingOpen: PendingOpen? = null

    /** One `open` call's channel result, answered once. */
    private class PendingOpen(private val result: MethodChannel.Result) {
        private var answered = false

        fun answer(opened: Boolean, status: Map<String, Any?>?) {
            if (answered) return
            answered = true
            result.success(mapOf("opened" to opened, "status" to status))
        }
    }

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
            // No module means no check on this phone: answer as if none runs.
            when (call.method) {
                "status", "stop", "clear" -> result.success(null)
                "isActive", "setLinkScheme", "handleLink", "handleNotification" -> result.success(false)
                "open" -> result.success(mapOf("opened" to false, "status" to null))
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
        // A newer open replaces an earlier one still waiting (its screen was
        // replaced or never reported a close): answer that one opened false
        // so its Dart future does not hang.
        pendingOpen?.answer(false, null)
        val pending = PendingOpen(result)
        pendingOpen = pending
        val opened =
            native.open(act) { status ->
                mainHandler.post {
                    if (pendingOpen === pending) pendingOpen = null
                    pending.answer(true, status)
                }
            }
        if (!opened) {
            if (pendingOpen === pending) pendingOpen = null
            pending.answer(false, null)
        }
    }

    companion object {
        const val DEFAULT_API_BASE_URL = "https://api.usesense.ai"
    }
}
