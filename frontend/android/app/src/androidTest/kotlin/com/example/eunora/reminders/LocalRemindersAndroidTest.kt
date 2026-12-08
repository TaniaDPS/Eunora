package com.example.eunora.reminders

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.Settings
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.Rule
import org.junit.rules.TestName
import org.junit.runner.RunWith

/** Real Android storage, permission/channel gates and receiver/notification delivery. */
@RunWith(AndroidJUnit4::class)
class LocalRemindersAndroidTest {
    @Test fun profileDeletionCancelsOwnedAlarmsAndKeepsForeignDeliveryLedger() {
        val ledger = JSONObject()
            .put("owned", JSONObject().put("owner", "server#profile"))
            .put("foreign", JSONObject().put("owner", "server#other"))
        runtime.replace(snapshot())
        assertTrue(prefs.edit().putString("delivered", ledger.toString()).commit())
        runtime.forget("server#other-unrelated")
        assertNotNull(prefs.getString("snapshot", null))
        runtime.forget("server#profile")
        assertNull(prefs.getString("snapshot", null))
        val retained = JSONObject(prefs.getString("delivered", "{}")!!)
        assertFalse(retained.has("owned"))
        assertTrue(retained.has("foreign"))
        assertVisible(0)
    }
    @get:Rule val testName = TestName()
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val prefs = context.getSharedPreferences("eunora_reminders", Context.MODE_PRIVATE)
    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val runtime get() = LocalReminders(context)
    private val now get() = System.currentTimeMillis()

    private fun shell(command: String) = ParcelFileDescriptor.AutoCloseInputStream(
        instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }
    private fun snapshot(key: String = "activity", kind: String = "agenda", owner: String = "server#profile", at: Long = now + 60_000): JSONObject = JSONObject()
        .put("owner", owner).put("zone", "UTC").put("expires_ms", now + LocalReminders.HOUR)
        .put("quiet_start", -1).put("quiet_end", -1).put("max_interventions_per_24_hours", 4)
        .put("items", JSONArray().put(JSONObject().put("key", key).put("kind", kind).put("at_ms", at)))
    private fun eligibleSnapshot(label: String, kind: String = "intervention", owner: String = "server#profile", at: Long = now - 1000): JSONObject {
        val id = java.util.UUID.nameUUIDFromBytes(label.toByteArray()).toString()
        val value = snapshot("intervention:$id:$at", kind, owner, at)
        val elapsed = android.os.SystemClock.elapsedRealtime()
        value.getJSONArray("items").getJSONObject(0)
            .put("intervention_id", id)
            .put("delivery_deadline_elapsed_ms", elapsed + 60_000L)
            .put("delivery_clock_offset_ms", now - elapsed)
        return value
    }
    private fun saved() = JSONObject(prefs.getString("snapshot", null)!!)
    private fun dispatch(key: String, generation: String, at: Long) = runtime.deliver(key, generation, at)
    private fun visible() = notifications.activeNotifications.filter { it.tag?.startsWith("eunora-reminder:") == true }
    private fun assertVisible(count: Int) {
        val until = android.os.SystemClock.elapsedRealtime() + 3000
        while (visible().size != count && android.os.SystemClock.elapsedRealtime() < until) android.os.SystemClock.sleep(25)
        assertEquals(count, visible().size)
    }

    @Before fun setup() {
        if (Build.VERSION.SDK_INT >= 33 && testName.methodName != "permissionDeniedAndExpiredSnapshotCannotDeliver") {
            shell("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        }
        shell("appops set ${context.packageName} POST_NOTIFICATION allow")
        runtime.clear()
        assertTrue(prefs.edit().clear().commit())
        runtime.status()
    }
    @After fun cleanup() { runtime.clear(); assertTrue(prefs.edit().clear().commit()) }

    @Test fun confirmedInterventionPostsWhenAnotherApplicationIsVisible() {
        shell("input keyevent KEYCODE_WAKEUP")
        shell("input keyevent 82")
        shell("am start -a android.settings.SETTINGS")
        instrumentation.waitForIdleSync()
        val at = now - 1000
        runtime.replace(eligibleSnapshot("background-app", at = at))
        assertVisible(1)
        val first = visible().single().postTime
        runtime.replace(eligibleSnapshot("background-app", at = at))
        assertEquals(first, visible().single().postTime)
    }

    @Test fun oldSkippedReceiptDoesNotSuppressFreshAuthorizedIntervention() {
        val at = now - 1000
        val value = eligibleSnapshot("retry", at = at)
        val item = value.getJSONArray("items").getJSONObject(0)
        val identity = java.security.MessageDigest.getInstance("SHA-256")
            .digest("server#profile\n${item.getString("key")}".toByteArray())
            .joinToString("") { "%02x".format(it) }
        val ledger = JSONObject().put(identity, JSONObject().put("sent", false)
            .put("owner", "server#profile").put("channel", "intervention").put("at", now))
        assertTrue(prefs.edit().putString("delivered", ledger.toString()).commit())
        runtime.replace(value)
        assertVisible(1)
        assertTrue(JSONObject(prefs.getString("delivered", "{}")!!).getJSONObject(identity).getBoolean("sent"))
    }

    @Test fun diagnosticUsesSameAudibleChannelWithoutConsumingQuota() {
        try {
            assertTrue(runtime.testIntervention("eunora.rest.recover_energy.v1"))
            val until = android.os.SystemClock.elapsedRealtime() + 3000
            while (notifications.activeNotifications.none { it.id == LocalReminders.TEST_INTERVENTION_ID } && android.os.SystemClock.elapsedRealtime() < until) android.os.SystemClock.sleep(25)
            val notice = notifications.activeNotifications.single { it.id == LocalReminders.TEST_INTERVENTION_ID }.notification
            assertEquals(InterventionNoticeCopy.message("eunora.rest.recover_energy.v1"), notice.extras.getCharSequence(Notification.EXTRA_TEXT).toString())
            if (Build.VERSION.SDK_INT >= 26) assertEquals(LocalReminders.INTERVENTION_CHANNEL, notice.channelId)
            assertEquals(0, JSONObject(prefs.getString("delivered", "{}")!!).length())
        } finally { notifications.cancel(LocalReminders.TEST_INTERVENTION_ID) }
    }

    @Test fun confirmedDueInterventionDeliversDuringReplaceWithoutWaitingForAnAlarm() {
        val at = now - 1000
        runtime.replace(eligibleSnapshot("live", at = at))
        assertVisible(1)
        val first = visible().single().postTime
        runtime.replace(eligibleSnapshot("live", at = at))
        assertEquals(first, visible().single().postTime)
        assertEquals(1, JSONObject(prefs.getString("delivered", "{}")!!).length())
        runtime.clear()
        runtime.restore()
        assertVisible(0)
    }

    @Test fun scheduledAlarmReachesTheRealReceiverWithoutFlutterAndDoesNotReplay() {
        shell("input keyevent KEYCODE_WAKEUP")
        shell("input keyevent 82")
        runtime.replace(snapshot(at = now + 1000))
        val current = saved()
        // Foreground, awake emulator: exercise the actual inexact alarm path.
        val until = android.os.SystemClock.elapsedRealtime() + 60_000
        var nextInspection = android.os.SystemClock.elapsedRealtime() + 5000
        while (visible().isEmpty() && android.os.SystemClock.elapsedRealtime() < until) {
            if (android.os.SystemClock.elapsedRealtime() >= nextInspection) {
                // Observes the real scheduler; does not force delivery or replace its alarm.
                shell("dumpsys alarm")
                nextInspection = android.os.SystemClock.elapsedRealtime() + 5000
            }
            android.os.SystemClock.sleep(100)
        }
        assertVisible(1)
        val first = visible().single().postTime
        context.sendBroadcast(Intent(context, ReminderReceiver::class.java).setAction("com.example.eunora.REMINDER")
            .putExtra("key", "activity").putExtra("generation", current.getString("generation")))
        instrumentation.waitForIdleSync()
        assertEquals(first, visible().single().postTime)
        assertEquals(1, JSONObject(prefs.getString("delivered", "{}")!!).length())
    }

    @Test fun oneOccurrenceIsReservedOnceAcrossProcessStyleRestoration() {
        val at = now + 60_000
        runtime.replace(snapshot(at = at))
        val generation = saved().getString("generation")
        // A new instance reads the durable snapshot, as after process recreation.
        LocalReminders(context).restore()
        dispatch("activity", generation, at)
        assertVisible(1)
        val firstTime = visible().single().postTime
        dispatch("activity", generation, at + 1000)
        assertEquals(firstTime, visible().single().postTime)
        runtime.replace(snapshot(at = at))
        dispatch("activity", saved().getString("generation"), at + 2000)
        assertEquals(firstTime, visible().single().postTime)
        assertEquals(1, JSONObject(prefs.getString("delivered", "{}")!!).length())
        assertFalse(visible().single().notification.extras.toString().contains("server#profile"))
    }

    @Test fun durableAuthorityIsScopedExpiresAndCannotReviveClearedOccurrences() {
        val at = now + 60_000
        runtime.replace(snapshot(at = at))
        val stored = saved()
        assertEquals(mapOf("activity" to at), LocalReminders(context).authorized("server#profile", at + 300_000))
        assertTrue(runtime.authorized("other-server#other-profile", at).isEmpty())
        assertTrue(runtime.authorized("server#profile", stored.getLong("expires_ms")).isEmpty())
        runtime.clear()
        assertTrue(LocalReminders(context).authorized("server#profile", at).isEmpty())
        // The ledger survives clearing, but cannot authorize a fresh schedule.
        runtime.replace(snapshot(at = at))
        dispatch("activity", saved().getString("generation"), at)
        runtime.clear()
        assertTrue(LocalReminders(context).authorized("server#profile", at).isEmpty())
    }

    @Test fun replacingCompletingOrClearingInvalidatesAlreadyQueuedBroadcasts() {
        val at = now + 60_000
        runtime.replace(snapshot(at = at)); val old = saved().getString("generation")
        runtime.replace(snapshot(key = "edited", at = at + 60_000))
        dispatch("activity", old, at)
        assertTrue(visible().isEmpty())
        val replacement = saved().getString("generation")
        runtime.clear() // Same native cancellation used before edits/completion/revocation/deletion.
        dispatch("edited", replacement, at + 60_000)
        assertTrue(visible().isEmpty())
        assertNull(prefs.getString("snapshot", null))
    }

    @Test fun expiredOrLegacyInterventionCannotPublishOrRestore() {
        runtime.replace(snapshot(kind = "intervention", at = now - 1000))
        assertVisible(0)
        val expired = eligibleSnapshot("expired")
        expired.getJSONArray("items").getJSONObject(0)
            .put("delivery_deadline_elapsed_ms", android.os.SystemClock.elapsedRealtime() - 1)
        runtime.replace(expired)
        runtime.restore()
        assertVisible(0)
    }

    @Test fun bootAndTimezoneRecoveryRetainInstantAndRecheckQuietHoursAtDelivery() {
        val at = now + 60_000
        val value = snapshot(kind = "intervention", at = at)
            .put("quiet_start", 0)
            .put("quiet_end", 1439)
        runtime.replace(value)
        val before = saved()
        ReminderReceiver().onReceive(context, Intent(Intent.ACTION_BOOT_COMPLETED))
        ReminderReceiver().onReceive(context, Intent(Intent.ACTION_TIMEZONE_CHANGED))
        assertEquals(at, saved().getJSONArray("items").getJSONObject(0).getLong("at_ms"))
        // An intentionally all-day quiet range (except its excluded final minute).
        val calendar = java.util.Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC")).apply { timeInMillis = at }
        value.put("quiet_start", (calendar.get(java.util.Calendar.HOUR_OF_DAY) * 60 + calendar.get(java.util.Calendar.MINUTE)))
            .put("quiet_end", (calendar.get(java.util.Calendar.HOUR_OF_DAY) * 60 + calendar.get(java.util.Calendar.MINUTE) + 1) % 1440)
        runtime.replace(value)
        dispatch("activity", before.getString("generation"), at)
        dispatch("activity", saved().getString("generation"), at)
        assertTrue(visible().isEmpty())
    }

    @Test fun permissionDeniedAndExpiredSnapshotCannotDeliver() {
        val at = now + 60_000
        if (Build.VERSION.SDK_INT >= 33) {
            // CI revokes before starting this instrumentation: revoking a granted
            // permission in this process would kill the runner. Seed the durable
            // pre-revocation authority to verify it is cleared after real denial.
            assertEquals("Revoke before starting instrumentation", PackageManager.PERMISSION_DENIED,
                context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS))
            shell("pm revoke ${context.packageName} android.permission.POST_NOTIFICATIONS")
            val previous = snapshot(at = at).put("generation", java.util.UUID.randomUUID().toString())
            assertTrue(prefs.edit().putString("snapshot", previous.toString()).commit())
        } else runtime.replace(snapshot(at = at))
        val generation = saved().getString("generation")
        shell("appops set ${context.packageName} POST_NOTIFICATION ignore")
        assertFalse(runtime.permitted())
        dispatch("activity", generation, at)
        assertTrue(visible().isEmpty())
        assertNull(prefs.getString("snapshot", null))
        shell("appops set ${context.packageName} POST_NOTIFICATION allow")
        if (Build.VERSION.SDK_INT >= 33) shell("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        runtime.replace(snapshot(at = at)); val current = saved()
        dispatch("activity", current.getString("generation"), current.getLong("expires_ms"))
        assertTrue(visible().isEmpty())
        assertNull(prefs.getString("snapshot", null))
    }

    @Test fun ownerChangeAndDailyInterventionQuotaDoNotMixProfiles() {
        val at = now - 1000
        runtime.replace(eligibleSnapshot("one", at = at).put("max_interventions_per_24_hours", 1))
        assertVisible(1)
        runtime.replace(eligibleSnapshot("two", "postponed", at = at).put("max_interventions_per_24_hours", 1))
        assertVisible(0)
        runtime.replace(eligibleSnapshot("two", "postponed", owner = "other-server#other-profile", at = at).put("max_interventions_per_24_hours", 1))
        assertVisible(1)
    }

    @Test fun newChannelsAllowHeadsUpAndExistingChannelChoicesRemainUntouched() {
        if (Build.VERSION.SDK_INT < 26) return // Priority is verified by real delivery below.
        val prefix = "eunora_test_${System.nanoTime()}"
        val fresh = "$prefix-new"
        val legacy = "$prefix-legacy"
        val blocked = "$prefix-blocked"
        try {
            runtime.ensureChannel(fresh, "Fresh", NotificationManager.IMPORTANCE_HIGH)
            assertEquals(NotificationManager.IMPORTANCE_HIGH, notifications.getNotificationChannel(fresh).importance)
            notifications.createNotificationChannel(NotificationChannel(legacy, "Legacy", NotificationManager.IMPORTANCE_DEFAULT))
            notifications.createNotificationChannel(NotificationChannel(blocked, "Blocked", NotificationManager.IMPORTANCE_NONE))
            runtime.ensureChannel(legacy, "Legacy", NotificationManager.IMPORTANCE_HIGH)
            runtime.ensureChannel(blocked, "Blocked", NotificationManager.IMPORTANCE_HIGH)
            assertEquals(NotificationManager.IMPORTANCE_DEFAULT, notifications.getNotificationChannel(legacy).importance)
            assertEquals(NotificationManager.IMPORTANCE_NONE, notifications.getNotificationChannel(blocked).importance)
            val intent = runtime.interventionSettingsIntent()
            assertEquals(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS, intent.action)
            assertEquals(LocalReminders.INTERVENTION_CHANNEL, intent.getStringExtra(Settings.EXTRA_CHANNEL_ID))
            assertEquals(context.packageName, intent.getStringExtra(Settings.EXTRA_APP_PACKAGE))
        } finally {
            for (id in listOf(fresh, legacy, blocked)) notifications.deleteNotificationChannel(id)
        }
    }

    @Test fun personalizedNoticeUsesPrivateCopyAndExplicitResponseActions() {
        val at = now - 1000
        val value = eligibleSnapshot("personalized", at = at)
        val item = value.getJSONArray("items").getJSONObject(0)
        val key = item.getString("key")
        val code = "eunora.rest.recover_energy.v1"
        item.put("notification_copy", code)
        runtime.replace(value)
        assertVisible(1)
        val notification = visible().single().notification
        assertEquals(InterventionNoticeCopy.message(code),
            notification.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString())
        assertEquals(listOf("Ver sugerencia", "En 10 min", "Ahora no"),
            notification.actions.map { it.title.toString() })
        assertEquals(3, notification.actions.map { it.actionIntent }.distinct().size)
        assertEquals("Tienes una sugerencia opcional.",
            notification.publicVersion.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString())
        val ledger = JSONObject(prefs.getString("delivered", "{}")!!)
        val record = ledger.getJSONObject(ledger.keys().next())
        val nonce = record.getString("response_nonce")
        assertTrue(runtime.validResponseIntent("server#profile", key, nonce))
        assertFalse(runtime.validResponseIntent("other#profile", key, nonce))
        assertFalse(runtime.validResponseIntent("server#profile", key, "forged"))
        assertFalse(runtime.validResponseIntent("server#profile", key, null))
        assertEquals(InterventionNoticeCopy.message("generic"), InterventionNoticeCopy.message("private free text"))
    }

    @Test fun interventionAndPostponedDeliverOneGenericHeadsUpEligibleNotification() {
        for (kind in listOf("intervention", "postponed")) {
            runtime.clear()
            val at = now - 1000
            runtime.replace(eligibleSnapshot(kind, kind, at = at))
            val generation = saved().getString("generation")
            val key = saved().getJSONArray("items").getJSONObject(0).getString("key")
            assertVisible(1)
            val shown = visible().single()
            val notification = shown.notification
            if (Build.VERSION.SDK_INT >= 26) {
                assertEquals(LocalReminders.INTERVENTION_CHANNEL, notification.channelId)
                assertEquals(NotificationManager.IMPORTANCE_HIGH, notifications.getNotificationChannel(notification.channelId).importance)
                assertEquals(com.example.eunora.focus.FocusOngoingService.softSound(context), notifications.getNotificationChannel(notification.channelId).sound)
            } else {
                @Suppress("DEPRECATION")
                assertEquals(Notification.PRIORITY_HIGH, notification.priority)
                assertEquals(com.example.eunora.focus.FocusOngoingService.softSound(context), notification.sound)
            }
            assertTrue(runtime.status()["intervention_heads_up"] as Boolean)
            assertEquals(Notification.VISIBILITY_PRIVATE, notification.visibility)
            assertEquals(Notification.CATEGORY_REMINDER, notification.category)
            assertEquals(if (kind == "postponed") "¿Retomamos tu sugerencia?" else "Un momento para ti",
                notification.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString())
            assertNull(notification.fullScreenIntent)
            assertFalse(notification.extras.toString().contains("server#profile"))
            dispatch(key, generation, at + 1000)
            assertEquals(shown.postTime, visible().single().postTime)
        }
        if (Build.VERSION.SDK_INT < 26) {
            assertEquals(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, runtime.interventionSettingsIntent().action)
        }
    }
}
