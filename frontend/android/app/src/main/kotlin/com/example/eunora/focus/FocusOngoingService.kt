package com.example.eunora.focus

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.ResultReceiver
import android.os.SystemClock
import com.example.eunora.MainActivity
import com.example.eunora.R
import com.example.eunora.usage.UsageCaptureRuntime
import com.example.eunora.usage.UsageCaptureService
import com.example.eunora.reminders.LocalReminders
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.Locale

/** Local clock and durable outbox. No credentials, usage data or network access. */
class FocusOngoingService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var state = JSONObject()
    private var explicitStop = false
    private var lastWall = System.currentTimeMillis()
    private var lastMono = SystemClock.elapsedRealtime()
    private var wakeLock: PowerManager.WakeLock? = null
    private val owner get() = state.optString("owner")
    private val session get() = state.optString("session")
    private val phase get() = state.optString("phase", "work")
    private val paused get() = state.optBoolean("paused")
    private val awaitingDecision get() = paused && state.optBoolean("awaiting_decision")
    private val pending get() = state.optBoolean("pending")
    private val ended get() = state.optBoolean("ended")
    private val end get() = state.optLong("end")
    private val events get() = state.optJSONArray("events") ?: JSONArray().also { state.put("events", it) }
    private val manager get() = getSystemService(NotificationManager::class.java)
    private val tick = object : Runnable {
        override fun run() {
            advance(System.currentTimeMillis())
            if (!ended) {
                if (System.currentTimeMillis() - state.optLong("checkpoint") >= 5_000) {
                    state.put("checkpoint", System.currentTimeMillis()); persist()
                }
                showNotice()
            }
        }
    }
    private val testAlarm = Runnable {
        if (!pending && !paused && !ended && phase == "work" && System.currentTimeMillis() < end) {
            manager.notify(87, builder("eunora_focus_test").setContentTitle("Prueba de aviso de enfoque")
                .setContentText("Este aviso de prueba no registra una intervención ni uso de otras apps.")
                .setAutoCancel(true).build())
        }
    }
    companion object {
        // Both foreground services use the same ID and channel. Android retains
        // the notification while either service still owns it.
        const val NOTIFICATION_ID = 86
        const val NOTIFICATION_CHANNEL = "eunora_focus_running"
        // Android persists channel sound settings. The previous channel was
        // intentionally vibration-only; use a new ID for the audible version.
        private const val LEGACY_WORK_ALERT_CHANNEL = "eunora_focus_transition"
        const val WORK_ALERT_CHANNEL = "eunora_focus_transition_sound_v2"
        const val WORK_ALERT_ID = 89
        const val REST_ALERT_ID = 88
        const val REST_ALERT_CHANNEL = "eunora_focus_rest_complete"
        fun ensureAlertChannels(context: Context) {
            if (Build.VERSION.SDK_INT < 26) return
            val manager = context.getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(WORK_ALERT_CHANNEL) == null) {
                val previous = manager.getNotificationChannel(LEGACY_WORK_ALERT_CHANNEL)
                val importance = previous?.importance ?: NotificationManager.IMPORTANCE_HIGH
                manager.createNotificationChannel(NotificationChannel(WORK_ALERT_CHANNEL, "Enfoque: inicio del descanso (sonido)", importance).apply {
                    description = "Un sonido suave y una vibración breve al terminar el enfoque."
                    // Preserve an explicitly chosen user sound when migrating.
                    if (Build.VERSION.SDK_INT >= 30 && previous?.hasUserSetSound() == true) {
                        setSound(previous.sound, previous.audioAttributes)
                    } else {
                        setSound(softSound(context), stageAudioAttributes())
                    }
                    enableVibration(previous?.shouldVibrate() ?: true)
                    if (previous?.shouldVibrate() != false) {
                        vibrationPattern = previous?.vibrationPattern ?: longArrayOf(0, 120)
                    }
                })
            }
            if (manager.getNotificationChannel(REST_ALERT_CHANNEL) == null) {
                manager.createNotificationChannel(NotificationChannel(REST_ALERT_CHANNEL, "Enfoque: fin del descanso", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Un sonido suave cuando puedes elegir otro bloque."
                    setSound(softSound(context), stageAudioAttributes())
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 100)
                })
            }
        }
        internal fun softSound(context: Context): Uri = Uri.parse("android.resource://${context.packageName}/raw/eunora_focus_chime")
        private fun stageAudioAttributes() = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        private fun clearStageAlerts(manager: NotificationManager) {
            manager.cancel(WORK_ALERT_ID)
            manager.cancel(REST_ALERT_ID)
        }
        private var active: FocusOngoingService? = null
        // Service lifecycle callbacks run on the main thread.
        fun sharedNotification(): Notification? = active?.takeIf { !it.ended && it.owner.isNotEmpty() && !it.explicitStop }?.buildNotice()
        fun refreshCaptureNotice() {
            val service = active?.takeIf { !it.ended && it.owner.isNotEmpty() && !it.explicitStop } ?: return
            service.manager.notify(NOTIFICATION_ID, service.buildNotice())
            UsageCaptureService.focusNoticePublished()
        }
        private fun prefs(context: Context) = context.getSharedPreferences("focus_clock_v2", Context.MODE_PRIVATE)
        private fun saved(context: Context) = runCatching { JSONObject(prefs(context).getString("clock", "{}")!!) }.getOrDefault(JSONObject())
        fun stop(context: Context, preserveAlert: Boolean = false) {
            active?.explicitStop = true
            prefs(context).edit().remove("clock").apply { if (!preserveAlert) remove("alerts") }.commit()
            context.stopService(Intent(context, FocusOngoingService::class.java))
            if (!preserveAlert) clearStageAlerts(context.getSystemService(NotificationManager::class.java))
        }
        fun forget(context: Context, owner: String?) {
            if (owner != null && (active?.owner == owner || saved(context).optString("owner") == owner)) stop(context)
        }
        fun updateIfRunning(command: Intent): Boolean {
            val service = active ?: return false
            if (service.owner != command.getStringExtra("owner")) return false
            return service.applyCommand(command)
        }
        fun settings(context: Context, owner: String, enabled: Boolean, zone: String, start: String?, end: String?) {
            val config = JSONObject().put("owner", owner).put("enabled", enabled).put("zone", zone)
                .put("start", start ?: "").put("end", end ?: "")
            prefs(context).edit().putString("alerts", config.toString()).commit()
        }
        fun markPending(owner: String): Boolean = active?.owner == owner
        fun test(): Boolean {
            val service = active ?: return false
            if (service.pending || service.paused || service.ended || service.phase != "work" || service.end <= System.currentTimeMillis() + 10_000) return false
            service.handler.removeCallbacks(service.testAlarm)
            service.handler.postDelayed(service.testAlarm, 10_000)
            return true
        }
        /** Return unacknowledged UUIDs; Dart persists them before sending to API. */
        fun journal(context: Context, owner: String, session: String, action: String?): Map<String, Any> {
            val service = active?.takeIf { it.owner == owner && it.session == session }
            if (action == "reset") {
                if (service != null || saved(context).let { it.optString("owner") == owner && it.optString("session") == session }) {
                    stop(context, true)
                }
                return mapOf("running" to false, "events" to emptyList<Any>())
            }
            if (service != null) {
                service.advance(System.currentTimeMillis())
                if (action != null) service.perform(action)
                return service.snapshot(true)
            }
            val stored = saved(context)
            if (stored.optString("owner") != owner || stored.optString("session") != session) return mapOf("running" to false, "events" to emptyList<Any>())
            // Process death / reboot: never invent work after the last checkpoint.
            if (!stored.optBoolean("ended") && !stored.optBoolean("paused") && !stored.optBoolean("pending")) {
                val outbox = stored.optJSONArray("events") ?: JSONArray()
                val at = minOf(stored.optLong("checkpoint"), stored.optLong("end"))
                outbox.put(JSONObject().put("id", UUID.randomUUID().toString()).put("action", "pause").put("at", at))
                stored.put("events", outbox).put("paused", true).put("interrupted", true)
                    .put("remaining", (stored.optLong("end") - at).coerceAtLeast(0))
                prefs(context).edit().putString("clock", stored.toString()).commit()
            }
            return snapshotOf(stored, false)
        }
        private fun snapshotOf(s: JSONObject, running: Boolean): Map<String, Any> {
            val list = s.optJSONArray("events") ?: JSONArray()
            return mapOf("running" to running, "interrupted" to s.optBoolean("interrupted"),
                "events" to (0 until list.length()).map { i ->
                    val e = list.getJSONObject(i)
                    mapOf("id" to e.getString("id"), "action" to e.getString("action"), "at" to e.getLong("at"))
                })
        }
    }
    private fun snapshot(running: Boolean) = snapshotOf(state, running)
    private fun persist() { if (session.isNotEmpty()) check(prefs(this).edit().putString("clock", state.toString()).commit()) }
    private fun record(action: String, at: Long) {
        if (phase == "work" && action == "resume") {
            UsageCaptureRuntime.focusWorkStartedIfActive(owner, at)
        }
        if (phase == "work" && !paused && action in setOf("pause", "start_rest", "completed", "abandoned")) {
            UsageCaptureRuntime.focusBoundaryIfActive(owner, session, at)
        }
        events.put(JSONObject().put("id", UUID.randomUUID().toString()).put("action", action).put("at", at))
    }
    override fun onCreate() {
        super.onCreate()
        active = this
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel("eunora_focus_running", "Enfoque en curso", NotificationManager.IMPORTANCE_LOW))
            manager.createNotificationChannel(NotificationChannel("eunora_focus_test", "Pruebas de aviso de enfoque", NotificationManager.IMPORTANCE_HIGH))
            LocalReminders(this).ensureChannel("eunora_focus", "Foco y descansos", NotificationManager.IMPORTANCE_DEFAULT)
            ensureAlertChannels(this)
        }
    }
    private fun openIntent() = PendingIntent.getActivity(this, 86,
        Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    private fun builder(channel: String): Notification.Builder {
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel) else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).apply {
                if (channel != "eunora_focus_running") { setPriority(Notification.PRIORITY_HIGH); setDefaults(Notification.DEFAULT_SOUND) }
            }
        }
        return b.setSmallIcon(R.drawable.ic_eunora_focus_notification)
            .setLargeIcon(BitmapFactory.decodeResource(resources, R.drawable.eunora_notification_logo))
            .setContentIntent(openIntent()).setVisibility(Notification.VISIBILITY_PRIVATE)
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val command = intent ?: run { stopSelf(); return START_NOT_STICKY }
        val action = command.getStringExtra("control")
        if (action != null) {
            if (command.getStringExtra("session") == session && command.getStringExtra("owner") == owner) {
                advance(System.currentTimeMillis()); perform(action)
            } else if (owner.isEmpty()) stopSelf()
            return START_NOT_STICKY
        }
        val applied = applyCommand(command)
        @Suppress("DEPRECATION")
        command.getParcelableExtra<ResultReceiver>("ready")?.send(if (applied) android.app.Activity.RESULT_OK else android.app.Activity.RESULT_CANCELED, null)
        if (!applied && owner.isEmpty()) stopSelf()
        return START_NOT_STICKY
    }
    private fun applyCommand(command: Intent): Boolean {
        val nextOwner = command.getStringExtra("owner") ?: return false
        val nextSession = command.getStringExtra("session") ?: ""
        if (owner.isNotEmpty() && owner != nextOwner) return false
        if (session.isNotEmpty() && session == nextSession) advance(System.currentTimeMillis())
        val ack = command.getStringArrayListExtra("ack")?.toSet() ?: emptySet()
        val previous = if (session == nextSession && owner == nextOwner) state else saved(this).takeIf { it.optString("owner") == nextOwner && it.optString("session") == nextSession }
        val unacked = JSONArray()
        previous?.optJSONArray("events")?.let { list ->
            for (i in 0 until list.length()) if (list.getJSONObject(i).getString("id") !in ack) unacked.put(list.getJSONObject(i))
        }
        // Never overwrite a newer native action with an older Flutter snapshot.
        if (unacked.length() > 0 || previous?.optBoolean("ended") == true) return false
        state = JSONObject().put("owner", nextOwner).put("session", nextSession)
            .put("end", command.getLongExtra("end", 0)).put("phase", command.getStringExtra("phase") ?: "work")
            .put("paused", command.getBooleanExtra("paused", false)).put("awaiting_decision", command.getBooleanExtra("awaiting_decision", false)).put("interrupted", command.getBooleanExtra("interrupted", false)).put("pending", command.getBooleanExtra("pending", false))
            .put("focus_ms", command.getLongExtra("focus_ms", 0)).put("rest_ms", command.getLongExtra("rest_ms", 0))
            .put("remaining", command.getLongExtra("remaining", 0)).put("checkpoint", System.currentTimeMillis())
            .put("events", unacked)
        lastWall = System.currentTimeMillis(); lastMono = SystemClock.elapsedRealtime()
        persist(); showNotice(); return true
    }
    private fun advance(now: Long) {
        if (pending || paused || ended || session.isEmpty()) return
        val mono = SystemClock.elapsedRealtime()
        if (kotlin.math.abs((now - lastWall) - (mono - lastMono)) > 2_000L) {
            val at = minOf(lastWall, end)
            record("pause", at); state.put("paused", true).put("remaining", (end - at).coerceAtLeast(0)).put("interrupted", true)
            persist(); alert("Sesión interrumpida", "La hora del dispositivo cambió. Abre Eunora para continuar."); showNotice(); return
        }
        lastWall = now; lastMono = mono
        val work = state.optLong("focus_ms")
        val rest = state.optLong("rest_ms")
        if (work <= 0) return
        if (now < end) return
        val at = end
        if (phase == "work" && rest > 0) {
            record("start_rest", at)
            state.put("phase", "rest").put("end", at + rest).put("checkpoint", at)
            persist()
            alert("Terminó tu bloque de enfoque", "Buen trabajo. Es momento de descansar.", stage = "rest_start")
            showNotice()
            return
        }
        if (phase == "rest") {
            val nextWork = state.optLong("focus_ms").coerceAtLeast(1)
            record("end_rest", at)
            state.put("phase", "work").put("end", at + nextWork).put("remaining", nextWork)
                .put("paused", true).put("awaiting_decision", true).put("checkpoint", at).put("interrupted", false)
            record("pause", at)
            persist()
            alert("Descanso finalizado", "Puedes hacer otro bloque de enfoque o terminar por hoy.", stage = "rest_end")
            showNotice()
            return
        }
        // Una sesión sin descanso termina al finalizar el bloque de enfoque.
        completeCycle("completed", end, automatic = true)
    }
    private fun completeCycle(action: String, at: Long, automatic: Boolean = false) {
        if (ended) return
        record(action, at)
        state.put("ended", true).put("checkpoint", at).put("remaining", 0)
        persist()
        clearStageAlerts(manager)
        // A manual finish needs no redundant alert. A focus with no rest
        // still announces its automatic deadline when the user is away.
        if (action == "completed" && automatic) {
            alert("Sesión finalizada", "Tu sesión terminó. Abre Eunora para ver el resumen.", stage = "session_end")
        }
        handler.removeCallbacks(tick); releaseWakeLock()
        // Keep the outbox until Flutter acknowledges the finish.
        @Suppress("DEPRECATION")
        stopForeground(true)
        UsageCaptureService.refreshStandaloneNotice()
        explicitStop = true; stopSelf()
    }

    private fun perform(action: String) {
        if (pending || ended || session.isEmpty()) return
        val now = System.currentTimeMillis()
        when (action) {
            "skip_work" -> {
                if ((applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) == 0 ||
                    phase != "work" || awaitingDecision) return
                val rest = state.optLong("rest_ms")
                if (rest <= 0) return
                if (paused) record("resume", now)
                record("start_rest", now)
                state.put("phase", "rest")
                    .put("end", now + rest)
                    .put("remaining", rest)
                    .put("paused", false)
                    .put("awaiting_decision", false)
                    .put("interrupted", false)
                clearStageAlerts(manager)
            }
            "pause", "interrupt" -> if (!paused) {
                record("pause", now); state.put("remaining", (end - now).coerceAtLeast(0)).put("paused", true)
                if (action == "interrupt") state.put("interrupted", true)
            } else return
            "resume" -> if (paused) {
                record("resume", now); state.put("end", now + state.optLong("remaining")).put("paused", false).put("awaiting_decision", false).put("interrupted", false)
                clearStageAlerts(manager)
            } else return
            "skip" -> {
                if (phase == "rest") {
                    if (paused) record("resume", now)
                    record("end_rest", now)
                } else if (awaitingDecision && paused) {
                    record("resume", now)
                } else return
                val nextWork = state.optLong("focus_ms").coerceAtLeast(1)
                state.put("phase", "work")
                    .put("end", now + nextWork)
                    .put("remaining", nextWork)
                    .put("paused", false)
                    .put("awaiting_decision", false)
                    .put("interrupted", false)
                clearStageAlerts(manager)
            }

            "completed", "abandoned" -> { completeCycle(action, now); return }
            else -> return
        }
        lastWall = now; lastMono = SystemClock.elapsedRealtime()
        state.put("checkpoint", now); persist()
        showNotice()
    }

    private fun alert(title: String, text: String, stage: String? = null) {
        // Retire previous stage notices even if the new one is suppressed by
        // policy. Do not replace an existing notification across channels.
        clearStageAlerts(manager)
        val config = runCatching { JSONObject(prefs(this).getString("alerts", "{}")!!) }.getOrDefault(JSONObject())
        if (config.optString("owner") != owner || !config.optBoolean("enabled") || !LocalReminders(this).permitted()) return
        // The profile's "Horario sin sugerencias" applies to automatic
        // interventions, not operational alerts for a user-started timer.
        // The explicit focus choice and Android notification permission still apply.
        val channel = when (stage) {
            "rest_start" -> WORK_ALERT_CHANNEL
            "rest_end", "session_end" -> REST_ALERT_CHANNEL
            else -> "eunora_focus"
        }
        val color = if (stage == "rest_start" || stage == "rest_end") 0xFF9162B9.toInt() else 0xFF176B66.toInt()
        val notice = builder(channel).setContentTitle(title).setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setColor(color).setAutoCancel(true).setShowWhen(true)
            .setOnlyAlertOnce(false)
            .setCategory(Notification.CATEGORY_REMINDER)
        if (Build.VERSION.SDK_INT < 26 && stage != null) {
            @Suppress("DEPRECATION")
            notice.setDefaults(0).setPriority(Notification.PRIORITY_HIGH)
                .setVibrate(longArrayOf(0, 120))
                .setSound(softSound(this))
        }
        if (stage == "rest_end") {
            notice.addAction(Notification.Action.Builder(null, "Otro bloque", control("resume")).build())
                .addAction(Notification.Action.Builder(null, "Finalizar", control("completed")).build())
        } else {
            notice.addAction(Notification.Action.Builder(null, "Abrir", openIntent()).build())
        }
        val id = if (stage == "rest_start") WORK_ALERT_ID else REST_ALERT_ID
        manager.notify(id, notice.build())
    }
    private fun control(action: String): PendingIntent = PendingIntent.getService(this, (session + action).hashCode(),
        Intent(this, FocusOngoingService::class.java).putExtra("owner", owner).putExtra("session", session).putExtra("control", action),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    private fun releaseWakeLock() { wakeLock?.let { if (it.isHeld) it.release() }; wakeLock = null }
    private fun buildNotice(): Notification {
        val rest = phase == "rest"
        val remaining = if (paused) state.optLong("remaining") else (end - System.currentTimeMillis()).coerceAtLeast(0)
        val seconds = (remaining + 999) / 1000
        val duration = state.optLong(if (rest) "rest_ms" else "focus_ms").coerceAtLeast(1)
        val color = if (paused) 0xFF718592.toInt() else if (rest) 0xFF9162B9.toInt() else 0xFF176B66.toInt()
        val title = if (pending) "Sincronizando enfoque" else if (state.optBoolean("interrupted")) "Sesión interrumpida" else if (awaitingDecision) "Descanso completado" else if (paused) "Sesión pausada" else "Sesión de enfoque"
        val phaseLabel = if (rest || awaitingDecision) "Descanso" else "Enfoque"
        val timeLabel = if (awaitingDecision) "Elige cómo continuar" else "${String.format(Locale.ROOT, "%02d:%02d", seconds / 60, seconds % 60)} restantes"
        val progress = (remaining * 1000 / duration).coerceIn(0, 1000).toInt()
        val b = builder(NOTIFICATION_CHANNEL)
            .setContentTitle(title)
            .setContentText(if (pending) "Esperando confirmación del servidor." else "$phaseLabel · $timeLabel")
            .setColor(color).setOnlyAlertOnce(true).setShowWhen(false).setOngoing(true)
            .setWhen(end).setUsesChronometer(false)
        if (!pending) {
            if (Build.VERSION.SDK_INT >= 24) {
                // A decorated custom notification already includes a progress bar.
                // Do not populate the native progress template or duplicate the logo.
                b.setLargeIcon(null as android.graphics.Bitmap?)
                val expanded = RemoteViews(packageName, R.layout.notification_focus_expanded)
                expanded.setTextViewText(R.id.focus_notice_title, title)
                expanded.setTextViewText(R.id.focus_notice_phase, phaseLabel)
                expanded.setTextViewText(R.id.focus_notice_remaining, "· $timeLabel")
                val textColor = if (paused) 0xFF405664.toInt() else if (rest) 0xFF66369A.toInt() else 0xFF176B66.toInt()
                expanded.setTextColor(R.id.focus_notice_phase, textColor)
                expanded.setTextColor(R.id.focus_notice_remaining, textColor)
                expanded.setInt(R.id.focus_notice_phase, "setBackgroundResource", if (paused) R.drawable.focus_notice_badge_paused else if (rest) R.drawable.focus_notice_badge_rest else R.drawable.focus_notice_badge_work)
                val bar = if (paused) R.id.focus_notice_progress_paused else if (rest) R.id.focus_notice_progress_rest else R.id.focus_notice_progress_work
                for (id in listOf(R.id.focus_notice_progress_work, R.id.focus_notice_progress_rest, R.id.focus_notice_progress_paused)) {
                    expanded.setViewVisibility(id, if (id == bar && !awaitingDecision) View.VISIBLE else View.GONE)
                }
                expanded.setProgressBar(bar, 1000, progress, false)
                expanded.setViewVisibility(R.id.focus_notice_capture, View.GONE)
                b.setCustomBigContentView(expanded).setStyle(Notification.DecoratedCustomViewStyle())
            } else if (!awaitingDecision) {
                b.setProgress(1000, progress, false)
            }
            if (paused) b.addAction(Notification.Action.Builder(null, if (awaitingDecision) "Otro bloque" else "Continuar", control("resume")).build())
                .addAction(Notification.Action.Builder(null, "Finalizar", control("completed")).build())
            else b.addAction(Notification.Action.Builder(null, "Pausar", control("pause")).build())
                .addAction(Notification.Action.Builder(null, "Abrir", openIntent()).build())
        }
        return b.build()
    }
    private fun showNotice() {
        if (ended) return
        val notice = buildNotice()
        if (Build.VERSION.SDK_INT >= 34) startForeground(NOTIFICATION_ID, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        else startForeground(NOTIFICATION_ID, notice)
        UsageCaptureService.focusNoticePublished()
        handler.removeCallbacks(tick)
        if (pending || paused) { handler.removeCallbacks(testAlarm); releaseWakeLock() }
        else {
            if (session.isNotEmpty() && wakeLock?.isHeld != true) {
                wakeLock = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Eunora:FocusClock").apply { setReferenceCounted(false); acquire(4 * 60 * 60 * 1000L) }
            }
            handler.postDelayed(tick, minOf(1000L, (end - System.currentTimeMillis()).coerceAtLeast(100)))
        }
    }
    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null); releaseWakeLock(); manager.cancel(87)
        if (!explicitStop && !pending && !ended && !paused && session.isNotEmpty()) {
            val at = minOf(System.currentTimeMillis(), end)
            record("pause", at); state.put("paused", true).put("interrupted", true).put("remaining", (end - at).coerceAtLeast(0))
            persist(); alert("Sesión interrumpida", "Abre Eunora para revisar y continuar.")
        }
        if (active === this) active = null
        // If the capture service has not yet processed the focus boundary,
        // keep its disclosure/action visible until it actually stops.
        UsageCaptureService.refreshStandaloneNotice()
        super.onDestroy()
    }
    override fun onBind(intent: Intent?): IBinder? = null
}
