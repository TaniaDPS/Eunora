package com.example.eunora.reminders

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import com.example.eunora.MainActivity
import com.example.eunora.R
import com.example.eunora.focus.FocusOngoingService
import org.json.JSONObject
import java.security.MessageDigest
import java.util.Calendar
import java.util.TimeZone

/** Only the last confirmed, bounded snapshot may deliver. Contains no personal text. */
class LocalReminders(private val context: Context) {
    private val prefs = context.getSharedPreferences("eunora_reminders", Context.MODE_PRIVATE)
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val alarms = context.getSystemService(AlarmManager::class.java)

    @Synchronized fun forget(owner: String) {
        if (snapshot()?.optString("owner") == owner) clear()
        val values = ledger()
        for (key in values.keys().asSequence().toList()) {
            if (values.optJSONObject(key)?.optString("owner") == owner) values.remove(key)
        }
        check(prefs.edit().putString("delivered", values.toString()).commit())
    }

    fun status(): Map<String, Any> {
        channels()
        return mapOf("permission" to if (permitted()) "granted" else "denied",
            "scheduled" to (snapshot()?.optJSONArray("items")?.length() ?: 0),
            "channels" to listOf("agenda", "goals", "focus", "intervention").associateWith {
                Build.VERSION.SDK_INT < 26 || if (it == "focus") {
                    listOf(FocusOngoingService.WORK_ALERT_CHANNEL, FocusOngoingService.REST_ALERT_CHANNEL).all { id ->
                        manager.getNotificationChannel(id)?.importance != NotificationManager.IMPORTANCE_NONE
                    }
                } else manager.getNotificationChannel(if (it == "intervention") INTERVENTION_CHANNEL else "eunora_$it")?.importance != NotificationManager.IMPORTANCE_NONE
            },
            "intervention_heads_up" to (permitted() && (Build.VERSION.SDK_INT < 26 ||
                (manager.getNotificationChannel(INTERVENTION_CHANNEL)?.let {
                    it.importance >= NotificationManager.IMPORTANCE_HIGH && it.sound != null
                } == true))))
    }

    private fun channels() {
        if (Build.VERSION.SDK_INT >= 26) {
            FocusOngoingService.ensureAlertChannels(context)
            for ((id, title) in listOf(
                "agenda" to "Agenda y hábitos",
                "goals" to "Objetivos",
                "focus" to "Foco y descansos"
            )) {
                ensureChannel("eunora_$id", title, NotificationManager.IMPORTANCE_DEFAULT)
            }
            ensureInterventionChannel()
        }
    }

    // Like the focus transition channel, use a new ID to fix immutable defaults
    // from previous releases. Preserve explicitly selected system settings.
    internal fun ensureInterventionChannel() {
        if (Build.VERSION.SDK_INT < 26 || manager.getNotificationChannel(INTERVENTION_CHANNEL) != null) return
        val old = manager.getNotificationChannel(LEGACY_INTERVENTION_CHANNEL)
        val preserveImportance = old != null && (old.importance == NotificationManager.IMPORTANCE_NONE ||
            (Build.VERSION.SDK_INT >= 29 && old.hasUserSetImportance()))
        val importance = if (preserveImportance) old!!.importance else NotificationManager.IMPORTANCE_HIGH
        manager.createNotificationChannel(NotificationChannel(INTERVENTION_CHANNEL, "Sugerencias de Eunora", importance).apply {
            description = "Avisos de bienestar mientras utilizas otras aplicaciones."
            if (Build.VERSION.SDK_INT >= 30 && old?.hasUserSetSound() == true) {
                setSound(old.sound, old.audioAttributes)
            } else {
                setSound(FocusOngoingService.softSound(context), AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            }
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 120)
        })
    }

    private fun interventionBuilder(): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, INTERVENTION_CHANNEL) else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
                .setSound(FocusOngoingService.softSound(context)).setVibrate(longArrayOf(0, 120))
        }
        return builder.setSmallIcon(R.drawable.ic_eunora_focus_notification)
            .setLargeIcon(BitmapFactory.decodeResource(context.resources, R.drawable.eunora_notification_logo))
            .setCategory(Notification.CATEGORY_REMINDER).setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
    }

    /** Explicit user-initiated diagnostic; never consumes an intervention quota. */
    fun testIntervention(copyKey: String = "generic"): Boolean {
        channels()
        if (!permitted() || (Build.VERSION.SDK_INT >= 26 &&
                manager.getNotificationChannel(INTERVENTION_CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE)) return false
        val text = InterventionNoticeCopy.message(copyKey)
        manager.notify(TEST_INTERVENTION_ID, interventionBuilder().setContentTitle("Sugerencia de prueba")
            .setContentText(text).setStyle(Notification.BigTextStyle().bigText(text)).build())
        trace("test_posted")
        return true
    }

    fun defenseIntervention(owner: String, id: String, copyKey: String): Boolean {
        channels()
        if (owner.isBlank() || !UUID_PATTERN.matches(id) || !permitted() ||
            (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(INTERVENTION_CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE)) return false
        fun action(response: String): PendingIntent = PendingIntent.getActivity(context, 0,
            Intent(context, MainActivity::class.java)
                .setAction("com.example.eunora.DEFENSE.$id.$response")
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("reminder_owner", owner).putExtra("reminder_kind", "defense_demo")
                .putExtra("reminder_intervention_id", id).putExtra("reminder_response", response),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val text = InterventionNoticeCopy.message(copyKey)
        manager.notify(TEST_INTERVENTION_ID, interventionBuilder()
            .setContentTitle("Sugerencia de demostración").setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text)).setContentIntent(action("open"))
            .addAction(Notification.Action.Builder(0, "Ver sugerencia", action("open")).build())
            .addAction(Notification.Action.Builder(0, "En 10 min", action("postponed")).build())
            .addAction(Notification.Action.Builder(0, "Ahora no", action("dismissed")).build()).build())
        return true
    }

    private fun trace(reason: String) {
        if ((context.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            android.util.Log.d("EunoraInterventions", reason)
        }
    }

    internal fun ensureChannel(id: String, title: String, importance: Int) {
        if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(id) == null) {
            // Existing channels belong to the user. Never delete, replace or raise them.
            manager.createNotificationChannel(NotificationChannel(id, title, importance))
        }
    }

    fun interventionSettingsIntent(): Intent = if (Build.VERSION.SDK_INT >= 26) {
        Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            .putExtra(Settings.EXTRA_CHANNEL_ID, INTERVENTION_CHANNEL)
    } else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"))

    fun permitted(): Boolean = manager.areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)

    private fun snapshot(): JSONObject? = runCatching { prefs.getString("snapshot", null)?.let { JSONObject(it) } }.getOrNull()
    /** Read only current authority for this owner; never reconstruct from delivery history. */
    @Synchronized fun authorized(owner: String, now: Long = System.currentTimeMillis()): Map<String, Long> {
        val current = snapshot() ?: return emptyMap()
        if (current.getString("owner") != owner || now >= current.getLong("expires_ms") || !permitted()) return emptyMap()
        val items = current.getJSONArray("items")
        return (0 until items.length()).associate { index ->
            val item = items.getJSONObject(index)
            item.getString("key") to item.getLong("at_ms")
        }
    }
    private fun ledger(): JSONObject = runCatching { JSONObject(prefs.getString("delivered", "{}")!!) }.getOrElse { JSONObject() }
    private fun digest(value: String) = MessageDigest.getInstance("SHA-256").digest(value.toByteArray())
        .joinToString("") { "%02x".format(it) }
    private fun identity(owner: String, key: String) = digest("$owner\n$key")

    // MainActivity is exported for the launcher. A response must originate from
    // our own immutable PendingIntent, not arbitrary extras supplied by another app.
    internal fun validResponseIntent(owner: String, occurrence: String, nonce: String?): Boolean {
        if (nonce.isNullOrBlank()) return false
        val record = ledger().optJSONObject(identity(owner, occurrence)) ?: return false
        return record.optString("owner") == owner && record.optBoolean("sent") &&
            record.optString("response_nonce") == nonce
    }
    private fun pending(owner: String, item: JSONObject, generation: String): PendingIntent = PendingIntent.getBroadcast(
        context, 0, Intent(context, ReminderReceiver::class.java)
            .setAction("com.example.eunora.REMINDER")
            .setData(Uri.parse("eunora://reminders/${identity(owner, item.getString("key"))}"))
            .putExtra("key", item.getString("key")).putExtra("generation", generation),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    @Synchronized fun clear(keepVisible: Set<String> = emptySet()) {
        val old = snapshot()
        // Invalidate durable authority before touching alarms/visible notifications.
        check(prefs.edit().remove("snapshot").commit())
        if (old != null) {
            val items = old.getJSONArray("items")
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                alarms.cancel(pending(old.getString("owner"), item, old.getString("generation")))
            }
            alarms.cancel(pending(old.getString("owner"), JSONObject().put("key", "policy-expiry"), old.getString("generation")))
        }
        for (notification in manager.activeNotifications) {
            if (notification.tag?.startsWith("eunora-reminder:") == true && notification.tag !in keepVisible) manager.cancel(notification.tag, notification.id)
        }
    }

    @Synchronized fun replace(value: JSONObject, now: Long = System.currentTimeMillis()) {
        require(value.getString("owner").isNotBlank())
        require(value.getLong("expires_ms") in (now + 1)..(now + DAY))
        require(value.getJSONArray("items").length() <= 180)
        require(TimeZone.getAvailableIDs().contains(value.getString("zone")))
        val items = value.getJSONArray("items")
        val keys = mutableSetOf<String>()
        for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            require(keys.add(item.getString("key")))
            require(item.getString("kind") in setOf("agenda", "habit", "goal", "focus", "rest", "intervention", "postponed"))
            require(item.getLong("at_ms") <= value.getLong("expires_ms"))
        }
        val keep = (0 until items.length()).map { items.getJSONObject(it) }.filter { item ->
            item.getString("kind") !in setOf("intervention", "postponed") ||
                (item.optLong("delivery_deadline_elapsed_ms", -1) > SystemClock.elapsedRealtime() &&
                    item.optLong("delivery_deadline_elapsed_ms", -1) <= SystemClock.elapsedRealtime() + 60_000L)
        }.map { "eunora-reminder:${identity(value.getString("owner"), it.getString("key"))}" }.toSet()
        clear(keep)
        if (!permitted()) { clear(); return }
        value.put("generation", java.util.UUID.randomUUID().toString())
        channels()
        check(prefs.edit().putString("snapshot", value.toString()).commit())
        restore(now, deliverDueInterventions = true)
    }

    @Synchronized fun restore(now: Long = System.currentTimeMillis(), deliverDueInterventions: Boolean = false) {
        val current = snapshot() ?: return
        if (!permitted() || now >= current.getLong("expires_ms")) { clear(); return }
        val delivered = ledger()
        val items = current.getJSONArray("items")
        if (deliverDueInterventions) {
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                if (item.getString("kind") in setOf("intervention", "postponed")) {
                    deliver(item.getString("key"), current.getString("generation"), now, fresh = true)
                }
            }
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, current.getLong("expires_ms"),
            pending(current.getString("owner"), JSONObject().put("key", "policy-expiry"), current.getString("generation")))
        for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            val at = item.getLong("at_ms")
            if (!delivered.has(identity(current.getString("owner"), item.getString("key"))) && now < at + HOUR) {
                if (item.getString("kind") in setOf("intervention", "postponed")) {
                    // Never schedule or restore an intervention from durable history.
                    continue
                } else {
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, maxOf(now + 1000, at),
                        pending(current.getString("owner"), item, current.getString("generation")))
                }
            }
        }
    }

    @Synchronized fun deliver(key: String?, generation: String?, now: Long = System.currentTimeMillis(), fresh: Boolean = false) {
        val current = snapshot() ?: return
        if (generation != current.getString("generation")) return
        if (!permitted() || now >= current.getLong("expires_ms")) { clear(); return }
        val items = current.getJSONArray("items")
        val item = (0 until items.length()).map { items.getJSONObject(it) }.firstOrNull { it.getString("key") == key } ?: return
        val at = item.getLong("at_ms")
        val isIntervention = item.getString("kind") in setOf("intervention", "postponed")
        if (now < at) { if (isIntervention) trace("not_due_device_clock"); return }
        if (isIntervention) {
            val elapsed = SystemClock.elapsedRealtime()
            val deadline = item.optLong("delivery_deadline_elapsed_ms", -1)
            val interventionId = item.optString("intervention_id")
            val offset = item.optLong("delivery_clock_offset_ms", Long.MIN_VALUE)
            if (!fresh || deadline <= elapsed || deadline > elapsed + 60_000L ||
                offset == Long.MIN_VALUE || kotlin.math.abs((now - elapsed) - offset) > 2_000L ||
                !UUID_PATTERN.matches(interventionId) || key != "intervention:$interventionId:$at") {
                trace("fresh_authorization_invalid_or_expired")
                return
            }
        }
        val id = identity(current.getString("owner"), item.getString("key"))
        val delivered = ledger()
        if (delivered.has(id) && (!isIntervention || delivered.optJSONObject(id)?.optBoolean("sent") == true)) {
            if (isIntervention) trace("already_posted")
            return
        }
        val calendar = Calendar.getInstance(TimeZone.getTimeZone(current.getString("zone"))).apply { timeInMillis = now }
        val minute = calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE)
        val kind = item.getString("kind")
        val channel = when (kind) {
            "agenda", "habit" -> "agenda"
            "goal" -> "goals"
            "focus", "rest" -> "focus"
            else -> "intervention"
        }
        val userRequested = isIntervention && item.optBoolean("user_requested")
        val count = delivered.keys().asSequence().count {
            val record = delivered.optJSONObject(it)
            record != null && record.optString("owner") == current.getString("owner") && record.optBoolean("sent") &&
                record.optString("channel") == "intervention" && !record.optBoolean("user_requested") && record.optLong("at") > now - DAY
        }
        val eligible = now < at + HOUR &&
                (channel != "intervention" ||
                        (!quiet(minute, current.optInt("quiet_start", -1), current.optInt("quiet_end", -1)) &&
                                now >= current.optLong("paused_until_ms", 0) &&
                                (userRequested || count < current.optInt("max_interventions_per_24_hours", 0)))) &&
                (Build.VERSION.SDK_INT < 26 ||
                        manager.getNotificationChannel(if (isIntervention) INTERVENTION_CHANNEL else "eunora_$channel")?.importance != NotificationManager.IMPORTANCE_NONE)
        if (isIntervention && !eligible) {
            // Quiet hours, quota and channel blocks are not delivery receipts.
            // A later fresh server authorization can try again.
            trace("blocked_by_quiet_hours_quota_or_channel")
            return
        }

        // Commit the reservation first: a crash may lose an alert, never replay it.
        val responseNonce = if (isIntervention) java.util.UUID.randomUUID().toString() else null
        val record = JSONObject().put("at", now).put("owner", current.getString("owner")).put("channel", channel).put("sent", eligible)
        if (responseNonce != null) record.put("response_nonce", responseNonce)
        if (userRequested) record.put("user_requested", true)
        delivered.put(id, record)
        for (entry in delivered.keys().asSequence().toList()) {
            if ((delivered.optJSONObject(entry)?.optLong("at") ?: 0) < now - 7 * DAY) delivered.remove(entry)
        }
        check(prefs.edit().putString("delivered", delivered.toString()).commit())
        if (!eligible) return
        val openIntent = Intent(context, MainActivity::class.java)
            .setAction("com.example.eunora.OPEN_REMINDER.$id")
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("reminder_owner", current.getString("owner"))
            .putExtra("reminder_kind", kind)
        if (isIntervention) {
            openIntent.putExtra("reminder_intervention_id", item.getString("intervention_id"))
            openIntent.putExtra("reminder_occurrence", item.getString("key"))
        }

        val open = PendingIntent.getActivity(
            context,
            0,
            openIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (isIntervention) interventionBuilder() else if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, "eunora_$channel") else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val title = when (kind) {
            "agenda" -> "Tienes una actividad programada"
            "habit" -> "Recuerda tus hábitos pendientes de hoy"
            "goal" -> "Un momento para avanzar en tus objetivos"
            "focus" -> "Terminó tu bloque de enfoque"
            "rest" -> "Terminó tu descanso"
            "postponed" -> "¿Retomamos tu sugerencia?"
            else -> "Un momento para ti"
        }
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) { clear(); return }
        val message = when (kind) {
            "agenda" -> "Es momento de revisar tu próxima actividad."
            "habit" -> "Un pequeño paso también cuenta."
            "goal" -> "Retoma lo que quieres lograr."
            "intervention", "postponed" -> InterventionNoticeCopy.message(item.optString("notification_copy"), item.optString("notification_reason"))
            else -> "Abre Eunora para revisar el estado actual."
        }
        if (isIntervention) {
            // Android displays at most three action buttons. All are explicit,
            // owner/occurrence-scoped Activity intents; opening is not acceptance.
            fun responseIntent(action: String): PendingIntent = PendingIntent.getActivity(
                context, 0, Intent(openIntent)
                    .setAction("com.example.eunora.REMINDER_RESPONSE.$id.$action")
                    .putExtra("reminder_response", action)
                    .putExtra("reminder_response_nonce", responseNonce),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            builder.setStyle(Notification.BigTextStyle().bigText(message))
                .setPublicVersion(interventionBuilder()
                    .setVisibility(Notification.VISIBILITY_PUBLIC)
                    .setContentTitle("Eunora")
                    .setContentText("Tienes una sugerencia opcional.").build())
                .addAction(Notification.Action.Builder(0, "Ver sugerencia", open).build())
                .addAction(Notification.Action.Builder(0, "En 10 min", responseIntent("postponed")).build())
                .addAction(Notification.Action.Builder(0, "Ahora no", responseIntent("dismissed")).build())
        }
        try {
            manager.notify("eunora-reminder:$id", 15, builder.setSmallIcon(if (isIntervention) R.drawable.ic_eunora_focus_notification else android.R.drawable.ic_popup_reminder)
                .setContentTitle(title).setContentText(message)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true).setContentIntent(open).build())
            if (isIntervention) trace("posted")
        } catch (failure: RuntimeException) {
            if (isIntervention) {
                // A known publication failure is not a successful delivery.
                delivered.getJSONObject(id).put("sent", false)
                check(prefs.edit().putString("delivered", delivered.toString()).commit())
                trace("notify_failed")
            }
            throw failure
        }
    }

    companion object {
        const val INTERVENTION_CHANNEL = "eunora_intervention_sound_v2"
        const val LEGACY_INTERVENTION_CHANNEL = "eunora_intervention"
        const val TEST_INTERVENTION_ID = 91
        val UUID_PATTERN = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
        const val HOUR = 3_600_000L
        const val DAY = 24 * HOUR
        fun quiet(minute: Int, start: Int, end: Int): Boolean = when {
            start !in 0..1439 || end !in 0..1439 -> false
            start <= end -> minute >= start && minute < end
            else -> minute >= start || minute < end
        }
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        synchronized(LocalReminders::class.java) {
            val reminders = LocalReminders(context)
            try {
                if (intent.action == "com.example.eunora.REMINDER") reminders.deliver(intent.getStringExtra("key"), intent.getStringExtra("generation"))
                else reminders.restore()
            } catch (_: Exception) { reminders.clear() }
        }
    }
}
