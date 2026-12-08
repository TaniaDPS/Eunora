package com.example.eunora

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import android.content.Intent
import android.provider.Settings
import com.example.eunora.usage.UsageCaptureRuntime
import com.example.eunora.reminders.LocalReminders
import android.Manifest
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.ResultReceiver
import android.net.Uri
import org.json.JSONObject
import com.example.eunora.focus.FocusOngoingService

class MainActivity : FlutterActivity() {
    private var reminderChannel: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.hasExtra("reminder_kind")) {
            reminderChannel?.invokeMethod("openReminder", null)
        }
    }
    private var resumed = false
    private var notificationRequest: MethodChannel.Result? = null
    private var exportRequest: MethodChannel.Result? = null
    private var exportContent: String? = null
    private var exportOwner: String? = null
    override fun onResume() { super.onResume(); resumed = true; reportOwnActivity() }
    override fun onPause() { resumed = false; reportOwnActivity(); super.onPause() }
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        reportOwnActivity()
    }
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onMultiWindowModeChanged(isInMultiWindowMode: Boolean) {
        super.onMultiWindowModeChanged(isInMultiWindowMode)
        reportOwnActivity()
    }
    private fun reportOwnActivity() {
        UsageCaptureRuntime.get(this).ownActivity(resumed,
            resumed && hasWindowFocus() && !isInMultiWindowMode, javaClass.name)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val reminders = LocalReminders(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eunora/focus-notice")
            .setMethodCallHandler(::handleFocusNotice)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eunora/privacy").setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
            when (call.method) {
                "saveExport" -> {
                    if (exportRequest != null || !resumed) result.error("export_busy", "Abre Eunora para guardar la copia.", null)
                    else {
                        exportContent = args["content"] as? String
                        exportOwner = args["owner"] as? String
                        exportRequest = result
                        try {
                            startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("application/json").putExtra(Intent.EXTRA_TITLE, "eunora-datos.json"), 1717)
                        } catch (_: Exception) {
                            exportRequest = null; exportContent = null; exportOwner = null
                            result.error("export_unavailable", "No pudimos abrir el selector de archivo.", null)
                        }
                    }
                }
                "discard" -> {
                    FocusOngoingService.forget(this, args["owner"] as? String)
                    if (exportOwner == args["owner"]) {
                        exportRequest?.success(false); exportRequest = null; exportContent = null; exportOwner = null
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        reminderChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "eunora/reminders"
        )
        reminderChannel!!.setMethodCallHandler { call, result ->
            try {
                synchronized(LocalReminders::class.java) {
                when (call.method) {
                    "takeOpen" -> {
                        val owner = intent.getStringExtra("reminder_owner")
                        val kind = intent.getStringExtra("reminder_kind")
                        val interventionId = intent.getStringExtra("reminder_intervention_id")
                        val occurrence = intent.getStringExtra("reminder_occurrence")
                        val response = intent.getStringExtra("reminder_response")
                        val responseNonce = intent.getStringExtra("reminder_response_nonce")
                        intent.removeExtra("reminder_response")
                        intent.removeExtra("reminder_response_nonce")
                        intent.removeExtra("reminder_intervention_id")
                        intent.removeExtra("reminder_occurrence")
                        intent.removeExtra("reminder_owner")
                        intent.removeExtra("reminder_kind")

                        val expectedOwner = call.argument<String>("owner")
                        if (
                            owner != null &&
                            owner == expectedOwner &&
                            kind in setOf("agenda", "habit", "goal")
                        ) {
                            result.success(mapOf("kind" to kind))
                        } else if (owner != null && owner == expectedOwner && kind == "defense_demo" &&
                            interventionId != null && LocalReminders.UUID_PATTERN.matches(interventionId) &&
                            response in setOf("open", "postponed", "dismissed")) {
                            result.success(mapOf("kind" to kind, "id" to interventionId, "response" to response))
                        } else if (owner != null && owner == expectedOwner &&
                            kind in setOf("intervention", "postponed") && interventionId != null &&
                            LocalReminders.UUID_PATTERN.matches(interventionId) &&
                            occurrence?.startsWith("intervention:$interventionId:") == true &&
                            occurrence.substringAfterLast(':').toLongOrNull() != null &&
                            (response == null || (response in setOf("postponed", "dismissed") &&
                                reminders.validResponseIntent(owner, occurrence, responseNonce)))) {
                            result.success(mapOf("kind" to "intervention", "id" to interventionId,
                                "occurrence" to occurrence, "response" to (response ?: "open")))
                        } else {
                            result.success(emptyMap<String, String>())
                        }
                    }
                    "deliveryClock" -> result.success(mapOf("elapsed_ms" to android.os.SystemClock.elapsedRealtime(),
                        "wall_ms" to System.currentTimeMillis()))
                    "status" -> result.success(reminders.status())
                    "testIntervention" -> result.success(mapOf("posted" to reminders.testIntervention(
                        call.argument<String>("notification_copy") ?: "generic")))
                    "defenseIntervention" -> result.success(mapOf("posted" to reminders.defenseIntervention(
                        call.argument<String>("owner") ?: "", call.argument<String>("id") ?: "",
                        call.argument<String>("notification_copy") ?: "generic")))
                    "authorized" -> result.success(mapOf("items" to reminders.authorized(call.argument<String>("owner")!!)))
                    "clear" -> { reminders.clear(); result.success(null) }
                    "forget" -> { reminders.forget((call.arguments as Map<*, *>)["owner"] as String); result.success(null) }
                    "replace" -> { reminders.replace(JSONObject(call.arguments as Map<*, *>)); result.success(reminders.status()) }
                    "requestPermission" -> {
                        reminders.status()
                        if (Build.VERSION.SDK_INT >= 33 && !reminders.permitted()) {
                            if (notificationRequest != null || !resumed) result.error("permission_busy", "Vuelve a intentarlo con Eunora visible.", null)
                            else { notificationRequest = result; requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1515) }
                        } else result.success(reminders.status())
                    }
                    "openSettings" -> {
                        startActivity(if (Build.VERSION.SDK_INT >= 26) Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                        result.success(null)
                    }
                    "openInterventionSettings" -> {
                        startActivity(reminders.interventionSettingsIntent())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
                }
            } catch (_: Exception) { result.error("reminders_unavailable", "No pudimos actualizar los avisos locales.", null) }
        }
        val runtime = UsageCaptureRuntime.get(this)
        val usageChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eunora/usage_capture")
        runtime.onConfirmationNeeded = { usageChannel.invokeMethod("confirmPolicy", null) }
        val backgroundChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eunora/usage_background")
        runtime.onBackgroundTick = {
            if (!resumed) backgroundChannel.invokeMethod("sync", null)
        }
        usageChannel.setMethodCallHandler { call, result ->
            if (call.method == "openSettings") {
                try { startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)); result.success(null) }
                catch (_: RuntimeException) { result.error("settings_unavailable", "No pudimos abrir el acceso de uso de Android.", null) }
                return@setMethodCallHandler
            }
            val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
            val foreground = resumed && args["foreground"] == true
            val ownExclusive = foreground && hasWindowFocus() && !isInMultiWindowMode
            runtime.dispatch({
                when (call.method) {
                    "status" -> runtime.status(args["owner"] as? String)
                    "configure" -> runtime.configure(args["owner"] as String, args["focus_id"] as? String,
                        (args["work_end_ms"] as? Number)?.toLong(), args["allowed"] == true, foreground, ownExclusive, args["general_usage"] == true)
                    "pause" -> runtime.pause(args["owner"] as String, args["paused"] == true, (args["expected_pause_version"] as? Number)?.toLong())
                    "stop" -> runtime.stop("checking", (args["at_ms"] as? Number)?.toLong() ?: System.currentTimeMillis())
                    "waitForConsent" -> runtime.waitForConsent()
                    "forget" -> runtime.forget(args["owner"] as String)
                    else -> throw IllegalArgumentException("Unsupported capture method")
                }
            }) { value, error ->
                if (error == null) result.success(value)
                else result.error("capture_unavailable", "No pudimos actualizar la captura local.", null)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        reminderChannel?.setMethodCallHandler(null)
        reminderChannel = null
        UsageCaptureRuntime.get(this).onConfirmationNeeded = null
        UsageCaptureRuntime.get(this).onBackgroundTick = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    internal fun handleFocusNotice(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
        fun reply(applied: Boolean) = result.success(mapOf("supported" to true, "applied" to applied,
            "notifications_allowed" to LocalReminders(this).permitted()))
        try {
            when (call.method) {
                "pending" -> reply(FocusOngoingService.markPending(args["owner"] as String))
                "settings" -> {
                    FocusOngoingService.settings(this, args["owner"] as String, args["enabled"] == true,
                        args["zone"] as String, args["start"] as? String, args["end"] as? String)
                    reply(true)
                }
                "journal" -> result.success(FocusOngoingService.journal(this, args["owner"] as String,
                    args["session"] as String, args["action"] as? String))
                "prepare", "sync" -> {
                    if (call.method == "sync" && args["active"] != true) {
                        FocusOngoingService.stop(this, args["preserve_alert"] == true)
                        reply(true)
                        return
                    }
                    val intent = Intent(this, FocusOngoingService::class.java)
                        .putExtra("owner", args["owner"] as String)
                        .putExtra("end", (args["end"] as Number).toLong())
                        .putExtra("phase", args["phase"] as String)
                        .putExtra("paused", args["paused"] == true)
                        .putExtra("awaiting_decision", args["awaiting_decision"] == true)
                        .putExtra("interrupted", args["interrupted"] == true)
                        .putExtra("pending", call.method == "prepare")
                        .putExtra("session", args["session"] as? String ?: "")
                        .putExtra("focus_ms", (args["focus_ms"] as? Number)?.toLong() ?: 0L)
                        .putExtra("rest_ms", (args["rest_ms"] as? Number)?.toLong() ?: 0L)
                        .putExtra("remaining", (args["remaining"] as? Number)?.toLong() ?: 0L)
                        .putStringArrayListExtra("ack", ArrayList((args["ack"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()))
                    if (FocusOngoingService.updateIfRunning(intent)) {
                        reply(true)
                    } else if (resumed) {
                        // Acknowledge only after Android has posted the foreground notice.
                        intent.putExtra("ready", object : ResultReceiver(Handler(mainLooper)) {
                            override fun onReceiveResult(resultCode: Int, resultData: Bundle?) {
                                reply(resultCode == RESULT_OK)
                            }
                        })
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                    } else reply(false)
                }
                "test" -> result.success(mapOf("scheduled" to (resumed && FocusOngoingService.test())))
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("focus_notice_unavailable", "No pudimos actualizar el aviso del foco.", null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 1515) {
            notificationRequest?.success(LocalReminders(this).status())
            notificationRequest = null
        }
    }

    @Deprecated("Activity result compatibility with the existing Flutter activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 1717) return
        val result = exportRequest ?: return
        val content = exportContent
        exportRequest = null; exportContent = null; exportOwner = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null || content == null) { result.success(false); return }
        Thread {
            val saved = runCatching {
                val stream = contentResolver.openOutputStream(uri, "wt") ?: throw IllegalStateException("No writable document")
                stream.use { it.write(content.toByteArray(Charsets.UTF_8)) }
            }.isSuccess
            runOnUiThread {
                if (saved) result.success(true)
                else result.error("export_failed", "No pudimos guardar la copia elegida.", null)
            }
        }.start()
    }
}
