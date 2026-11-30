package com.usesense.flutter

import android.app.Activity
import android.os.Handler
import android.os.Looper
import com.usesense.sdk.flows.FlowAppearance
import com.usesense.sdk.flows.FlowCopy
import com.usesense.sdk.flows.FlowError
import com.usesense.sdk.flows.FlowOutcome
import com.usesense.sdk.flows.FlowRunResult
import com.usesense.sdk.flows.FlowRunState
import com.usesense.sdk.flows.FlowsCallback
import com.usesense.sdk.flows.UseSenseFlows
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * MethodChannel bridge for the Flows runner. Sits alongside the existing
 * Pigeon-generated Sessions surface, sidestepping pigeon regen. Channel
 * name: `com.usesense.flutter/flows`. Single inbound method: `runFlow`.
 *
 * On success the result is a Map<String, Any?> with flowRunId/state/outcome
 * and pendingReason (Human at Address, carried here rather than via Pigeon);
 * on failure the result is a FlutterError with the FlowError code as `code`.
 */
class UseSenseFlowsBridge {
    private val mainHandler = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result, activity: Activity?) {
        when (call.method) {
            "runFlow" -> {
                val flowRunId = call.argument<String>("flowRunId")
                val sdkToken = call.argument<String>("sdkToken")
                val apiBaseUrl = call.argument<String>("apiBaseUrl") ?: "https://api.usesense.ai"
                if (flowRunId == null || sdkToken == null) {
                    result.error("unknown", "flowRunId and sdkToken are required", null)
                    return
                }
                val act = activity ?: run {
                    result.error("unknown", "No current activity to launch from", null)
                    return
                }

                // White-label overrides (Phase 1c / Phase 2). Each arrives as a
                // camelCase Map that the native FlowAppearance/FlowCopy decoders
                // accept (they read camelCase and snake_case). A null or
                // malformed map leaves the override null so the runner falls back
                // to server branding then built-in defaults.
                val appearance = (call.argument<Map<String, Any?>>("appearance"))
                    ?.let { runCatching { FlowAppearance.decode(JSONObject(it)) }.getOrNull() }
                val copy = (call.argument<Map<String, Any?>>("copy"))
                    ?.let { runCatching { FlowCopy.decode(JSONObject(it)) }.getOrNull() }

                val callback = object : FlowsCallback {
                    override fun onResult(r: FlowRunResult) {
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "flowRunId" to r.flowRunId,
                                    "state" to stateWire(r.state),
                                    "outcome" to r.outcome?.let { outcomeWire(it) },
                                    // Human at Address (SDK-39): `awaiting_observation`
                                    // after the observation setup. Null on a native
                                    // SDK without the address module.
                                    "pendingReason" to addressNative.pendingReason(r),
                                ),
                            )
                        }
                    }

                    override fun onError(error: FlowError) {
                        mainHandler.post {
                            result.error(error.code.wire, error.message, null)
                        }
                    }
                }

                UseSenseFlows.run(
                    activity = act,
                    flowRunId = flowRunId,
                    sdkToken = sdkToken,
                    callback = callback,
                    apiBaseUrl = apiBaseUrl,
                    appearance = appearance,
                    copy = copy,
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun stateWire(state: FlowRunState): String = state.wire

    private fun outcomeWire(outcome: FlowOutcome): String = outcome.wire
}
