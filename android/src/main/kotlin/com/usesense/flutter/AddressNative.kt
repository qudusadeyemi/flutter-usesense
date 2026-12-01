package com.usesense.flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import com.usesense.sdk.flows.FlowRunResult

/**
 * The plugin's one seam to the native address module
 * (`com.usesense.sdk.address.UseSenseAddress`).
 *
 * The module ships in a native SDK release newer than the one this plugin may
 * be pinned to, so the typed calls live in a source set the Gradle build picks:
 * `src/addressOn` when the pinned `ai.usesense:sdk` carries the module, else
 * `src/addressOff`, whose [available] is false and whose calls do nothing. See
 * `addressModuleMinAndroid` in `android/build.gradle.kts`.
 */
internal interface AddressNative {
    /** True when the native SDK in this build carries the address module. */
    val available: Boolean

    fun configure(context: Context)

    fun configure(scheme: String): Boolean

    /** The status as a channel map, or null when no check runs on this phone. */
    fun status(context: Context): Map<String, Any?>?

    fun isActive(context: Context): Boolean

    /** False, showing nothing, when no check runs. [onClosed] hears the status at close. */
    fun open(activity: Activity, onClosed: (Map<String, Any?>?) -> Unit): Boolean

    fun handleLink(activity: Activity, url: String, apiBaseUrl: String): Boolean

    fun handleNotification(intent: Intent): Boolean

    fun stop(context: Context)

    fun clear(context: Context)

    /** `FlowRunResult.pendingReason` (`awaiting_observation`), null before the module. */
    fun pendingReason(result: FlowRunResult): String?
}

internal val addressNative: AddressNative = AddressNativeImpl
