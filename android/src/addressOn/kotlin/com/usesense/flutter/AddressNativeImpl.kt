package com.usesense.flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.usesense.sdk.address.ObservationStatus
import com.usesense.sdk.address.UseSenseAddress
import com.usesense.sdk.flows.FlowRunResult

/**
 * Compiled when the pinned native SDK carries the address module (see
 * `addressModuleMinAndroid` in `android/build.gradle.kts`): typed calls into
 * `com.usesense.sdk.address.UseSenseAddress`.
 */
internal object AddressNativeImpl : AddressNative {
    override val available: Boolean = true

    override fun configure(context: Context) = UseSenseAddress.configure(context)

    override fun configure(scheme: String): Boolean = UseSenseAddress.configure(scheme)

    override fun status(context: Context): Map<String, Any?>? =
        UseSenseAddress.status(context)?.let(::toMap)

    override fun isActive(context: Context): Boolean = UseSenseAddress.isActive(context)

    override fun open(activity: Activity, onClosed: (Map<String, Any?>?) -> Unit): Boolean =
        UseSenseAddress.open(activity) { status -> onClosed(status?.let(::toMap)) }

    override fun handleLink(activity: Activity, url: String, apiBaseUrl: String): Boolean =
        UseSenseAddress.handle(activity, Intent(Intent.ACTION_VIEW, Uri.parse(url)), apiBaseUrl)

    override fun handleNotification(intent: Intent): Boolean = UseSenseAddress.handleNotification(intent)

    override fun stop(context: Context) = UseSenseAddress.stop(context)

    override fun clear(context: Context) = UseSenseAddress.clear(context)

    override fun pendingReason(result: FlowRunResult): String? = result.pendingReason

    private fun toMap(s: ObservationStatus): Map<String, Any?> =
        mapOf(
            "windowId" to s.windowId,
            "route" to s.route,
            "collecting" to s.collecting,
            "health" to s.health,
            "unitsConfirmed" to s.unitsConfirmed,
            "unitsNeeded" to s.unitsNeeded,
            "nextAction" to s.nextAction,
            "endsAtMs" to s.endsAtMs,
            "queuedBursts" to s.queuedBursts,
        )
}
