package com.usesense.flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.util.Log
import com.usesense.sdk.flows.FlowRunResult

/**
 * Compiled while the pinned native SDK has no address module (see
 * `addressModuleMinAndroid` in `android/build.gradle.kts`). Nothing runs:
 * every Dart call is a no-op (false, null, `opened: false`), and `configure` logs
 * once so a host that already added the launch line sees why nothing happens.
 */
internal object AddressNativeImpl : AddressNative {
    override val available: Boolean = false

    @Volatile private var warned = false

    private fun warn() {
        if (warned) return
        warned = true
        runCatching {
            Log.w(
                "UseSenseAddress",
                "This build's native UseSense SDK has no address module; UseSenseAddress calls do nothing.",
            )
        }
    }

    override fun configure(context: Context) = warn()

    override fun configure(scheme: String): Boolean {
        warn()
        return false
    }

    override fun status(context: Context): Map<String, Any?>? = null

    override fun isActive(context: Context): Boolean = false

    override fun open(activity: Activity, onClosed: (Map<String, Any?>?) -> Unit): Boolean = false

    override fun handleLink(activity: Activity, url: String, apiBaseUrl: String): Boolean = false

    override fun handleNotification(intent: Intent): Boolean = false

    override fun stop(context: Context) = Unit

    override fun clear(context: Context) = Unit

    override fun pendingReason(result: FlowRunResult): String? = null
}
