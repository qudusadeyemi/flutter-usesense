package com.usesense.flutter

import android.content.Context

/**
 * The launch call of the address module for Flutter apps (HaA SDK-41).
 *
 * Call it once in your `Application.onCreate`, in native code, so the module
 * can register again what a cold start or a reboot dropped and send the
 * launch heartbeat before any Flutter code runs:
 *
 * ```kotlin
 * class MainApplication : Application() {
 *     override fun onCreate() {
 *         super.onCreate()
 *         UseSenseFlutterAddress.configure(this)            // or configure(this, "acmebank")
 *     }
 * }
 * ```
 *
 * It forwards to the native `com.usesense.sdk.address.UseSenseAddress.configure`,
 * which your app cannot import directly (the plugin keeps the native SDK off
 * your app's compile classpath). It never throws, and does nothing when no
 * address check runs on the phone or the native SDK has no address module.
 */
object UseSenseFlutterAddress {
    /** True when this build's native SDK carries the address module. */
    @JvmStatic
    val isAvailable: Boolean get() = addressNative.available

    /** Call once in `Application.onCreate`. */
    @JvmStatic
    fun configure(context: Context) = addressNative.configure(context)

    /**
     * [configure] plus your organisation's reminder link scheme (the
     * `deep_link_scheme` set in the dashboard). Returns false when the scheme
     * was refused; the module then takes no reminder link.
     */
    @JvmStatic
    fun configure(context: Context, addressDeepLinkScheme: String): Boolean {
        addressNative.configure(context)
        return addressNative.configure(addressDeepLinkScheme)
    }
}
