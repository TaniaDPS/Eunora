package com.example.eunora.usage

import android.content.Context
import android.content.Intent
import android.app.AppOpsManager
import android.app.Notification
import android.app.NotificationManager
import com.example.eunora.focus.FocusOngoingService
import android.os.Process
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.Settings
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class UsageCaptureAndroidTest {
    @Test fun generalWindowKeepsExplicitContextWithoutFocusId() {
        val store = UsageWindowStore(context, "be8-general-window-test")
        store.forget(owner)
        store.bind(owner)
        val end = System.currentTimeMillis()
        store.append(UsageWindow(end - 60_000L, end, null,
            mapOf("social" to CategoryUsage(20_000L, 1)), 0L, 0L, 40_000L,
            captureContext = "general_usage_v1"), end)
        val windows = store.snapshot(owner, end)["windows"] as List<*>
        val row = windows.single() as Map<*, *>
        assertEquals("general_usage_v1", row["capture_context"])
        assertNull(row["focus_session_id"])
        store.invalidateContextAfter(end - 1L)
        val invalid = (store.snapshot(owner, end)["windows"] as List<*>).single() as Map<*, *>
        assertEquals("invalid_general", invalid["capture_context"])
        store.forget(owner)
    }

    @Test fun legacyManualPauseRecoversButRevocationGuardSurvivesRestart() {
        val name = "usage-pause-migration-test"
        val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
        assertTrue(prefs.edit().clear().putString("owner", owner)
            .putBoolean("paused", true).putLong("pause_version", 3L).commit())
        val legacy = UsageWindowStore(context, name)
        assertTrue(legacy.paused)
        legacy.recoverLegacyPause()
        assertFalse(legacy.paused)
        assertEquals(4L, legacy.pauseVersion)
        val restored = UsageWindowStore(context, name)
        assertFalse(restored.paused)
        restored.setPaused(true)
        val guarded = UsageWindowStore(context, name)
        guarded.recoverLegacyPause()
        assertTrue(guarded.paused)
        assertEquals(5L, guarded.pauseVersion)
        guarded.setPaused(false)
        assertFalse(UsageWindowStore(context, name).paused)
        guarded.forget(owner)
    }

    @Test fun deletedOwnerForgetsPrivateUsageAndAutomaticBackupIsDisabled() {
        val store = UsageWindowStore(context, "p17-test-usage")
        store.bind(owner)
        store.setPaused(true)
        store.forget("foreign-owner")
        assertEquals(owner, UsageWindowStore(context, "p17-test-usage").owner)
        store.forget(owner)
        val restored = UsageWindowStore(context, "p17-test-usage")
        assertEquals("", restored.owner)
        assertEquals(0L, restored.lastEnd)
        assertEquals(0, context.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_ALLOW_BACKUP)
    }
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context: Context = instrumentation.targetContext
    private val runtime = UsageCaptureRuntime.get(context)
    private val owner = "instrumented-owner"

    private fun shell(command: String): String = ParcelFileDescriptor.AutoCloseInputStream(
        instrumentation.uiAutomation.executeShellCommand(command)
    ).bufferedReader().use { it.readText() }

    private fun call(action: () -> Map<String, Any?>): Map<String, Any?> {
        val ready = CountDownLatch(1)
        var output: Map<String, Any?>? = null
        var failure: Exception? = null
        runtime.dispatch(action) { value, error -> output = value; failure = error; ready.countDown() }
        assertTrue("Native capture worker did not respond", ready.await(15, TimeUnit.SECONDS))
        if (failure != null) throw failure!!
        return output!!
    }

    private fun launch() {
        val intent = Intent(context, UsageCaptureTestActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        instrumentation.startActivitySync(intent)
        instrumentation.waitForIdleSync()
    }

    private fun allow() {
        shell("input keyevent KEYCODE_WAKEUP")
        shell("input keyevent 82")
        shell("appops set ${context.packageName} GET_USAGE_STATS allow")
        assertEquals("granted", AndroidUsageReader(context).access())
    }

    private fun start(general: Boolean = false): Map<String, Any?> {
        allow(); launch()
        val state = call { runtime.status(owner) }
        call { runtime.pause(owner, false, (state["pause_version"] as? Number)?.toLong() ?: 0) }
        call {
            runtime.configure(owner,
                if (general) null else "00000000-0000-4000-8000-000000000001",
                if (general) null else System.currentTimeMillis() + 300_000,
                true, true, generalUsage = general)
        }
        val limit = SystemClock.elapsedRealtime() + 10_000
        while (SystemClock.elapsedRealtime() < limit) {
            val current = call { runtime.status(owner) }
            if (current["running"] == true) return current
            SystemClock.sleep(100)
        }
        throw AssertionError("Foreground capture did not start")
    }

    @Before fun clean() { call { runtime.stop("test_setup", System.currentTimeMillis()) } }
    @After fun finish() {
        call { runtime.stop("test_finished", System.currentTimeMillis()) }
        shell("appops set ${context.packageName} GET_USAGE_STATS ignore")
    }

    @Test fun activeCaptureRequestsBackgroundSyncAfterLeavingActivity() {
        if (Build.VERSION.SDK_INT >= 33) shell("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        start(general = true)
        shell("input keyevent KEYCODE_HOME")
        instrumentation.waitForIdleSync()
        val sync = CountDownLatch(1)
        val previous = runtime.onBackgroundTick
        try {
            runtime.onBackgroundTick = { sync.countDown() }
            assertTrue("Native capture must drive sync while the activity is hidden",
                sync.await(USAGE_POLL_MS * 2, TimeUnit.MILLISECONDS))
            assertTrue(call { runtime.status(owner) }["running"] == true)
        } finally {
            runtime.onBackgroundTick = previous
        }
    }

    @Test fun captureAndFocusShareOneNoticeWithoutCapturePauseAction() {
        if (Build.VERSION.SDK_INT >= 33) shell("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        shell("appops set ${context.packageName} POST_NOTIFICATION allow")
        val manager = context.getSystemService(NotificationManager::class.java)
        fun notice() = manager.activeNotifications.firstOrNull { it.id == FocusOngoingService.NOTIFICATION_ID }?.notification
        fun await(condition: () -> Boolean) {
            val deadline = SystemClock.elapsedRealtime() + 15_000
            while (!condition() && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100)
            assertTrue(condition())
        }
        try {
            start()
            await { notice()?.extras?.getString(Notification.EXTRA_TITLE) == "Foco de Eunora" }
            assertTrue(notice()?.actions.orEmpty().none { it.title.toString() == "Pausar captura" })
            val intent = Intent(context, FocusOngoingService::class.java)
                .putExtra("owner", owner)
                .putExtra("session", "00000000-0000-4000-8000-000000000001")
                .putExtra("phase", "work")
                .putExtra("end", System.currentTimeMillis() + 120_000L)
                .putExtra("focus_ms", 120_000L)
                .putExtra("rest_ms", 60_000L)
            instrumentation.runOnMainSync {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
            }
            await { notice()?.extras?.getString(Notification.EXTRA_TITLE) == "Sesión de enfoque" &&
                notice()?.actions.orEmpty().none { it.title.toString() == "Pausar captura" } }
            assertFalse(manager.activeNotifications.any { it.id == 84 })
            if (Build.VERSION.SDK_INT >= 24) {
                assertNotNull(notice()?.bigContentView)
                assertEquals(0, notice()?.extras?.getInt(Notification.EXTRA_PROGRESS_MAX, 0))
            }
            // Revocation still stops capture without ending the timer.
            call { runtime.pause(owner, true) }
            await { call { runtime.status(owner) }["running"] == false &&
                notice()?.extras?.getString(Notification.EXTRA_TITLE) == "Sesión de enfoque" &&
                notice()?.actions.orEmpty().none { it.title.toString() == "Pausar captura" } }
            assertFalse(manager.activeNotifications.any { it.id == 84 })
        } finally {
            instrumentation.runOnMainSync { FocusOngoingService.stop(context) }
            call { runtime.stop("test_finished", System.currentTimeMillis()) }
            await { notice() == null }
        }
    }

    @Test fun generalCaptureRefreshDoesNotRepostUnchangedNotice() {
        if (Build.VERSION.SDK_INT >= 33) shell("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        shell("appops set ${context.packageName} POST_NOTIFICATION allow")
        val manager = context.getSystemService(NotificationManager::class.java)
        fun notice() = manager.activeNotifications.firstOrNull {
            it.id == FocusOngoingService.NOTIFICATION_ID && it.tag == null
        }
        start(general = true)
        val deadline = SystemClock.elapsedRealtime() + 15_000
        while (notice()?.notification?.extras?.getString(Notification.EXTRA_TITLE) != "Uso de apps · Eunora" &&
            SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100)
        val first = checkNotNull(notice())
        assertEquals("Uso de apps · Eunora", first.notification.extras.getString(Notification.EXTRA_TITLE))
        assertFalse(first.notification.extras.getBoolean(Notification.EXTRA_SHOW_WHEN, true))
        SystemClock.sleep(200)
        // The same configuration is renewed on app resume and consent checks.
        repeat(3) {
            call { runtime.configure(owner, null, null, true, true, generalUsage = true) }
            instrumentation.waitForIdleSync()
        }
        SystemClock.sleep(300)
        val after = checkNotNull(notice())
        assertEquals(first.postTime, after.postTime)
        assertEquals(first.notification.`when`, after.notification.`when`)
        assertEquals(true, call { runtime.status(owner) }["running"])
    }

    @Test fun deniedPermissionDoesNotReturnEmptyUsageAsIfItWereZero() {
        shell("appops set ${context.packageName} GET_USAGE_STATS ignore")
        val reader = AndroidUsageReader(context)
        assertEquals("denied", reader.access())
        val now = System.currentTimeMillis()
        assertNull(reader.read(now - 60_000, now))
    }

    @Test fun actualAppTransitionsProduceLocalCategoryDurations() {
        val run = (InstrumentationRegistry.getArguments().getString("diagnostic_run", "full") ?: "full")
            .filter { it.isLetterOrDigit() }
        val output = File(context.cacheDir, "usage-$run.jsonl")
        output.writeText("")
        fun role(app: String) = when (app) {
            "com.android.settings" -> "SETTINGS"
            context.packageName -> "OWN"
            else -> "OTHER"
        }
        fun signalsJson(signals: Collection<UsageSignal>) = JSONArray().also { array ->
            signals.forEach { array.put(JSONObject().put("at", it.at).put("kind", it.kind.name).put("role", role(it.app))) }
        }
        fun record(value: JSONObject) { output.appendText(value.toString() + "\n") }
        assertEquals(context.applicationInfo.uid, Process.myUid())
        allow()
        val start = System.currentTimeMillis()
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(start, context.packageName, Build.VERSION.SDK_INT >= 29, "focus", rows::add)
        var raw = JSONArray()
        val reader = AndroidUsageReader(context) { at, type, app ->
            raw.put(JSONObject().put("at", at).put("type", type).put("role", role(app)))
        }
        val productionSeen = linkedSetOf<UsageSignal>()
        val referenceSeen = linkedSetOf<UsageSignal>()
        val committed = linkedSetOf<UsageSignal>()
        var productionBatch = emptyList<UsageSignal>()
        fun query(phase: String, from: Long, to: Long): List<UsageSignal>? {
            assertTrue("Retrospective state reconstruction must stay bounded", from >= start - USAGE_LOOKBACK_MS)
            raw = JSONArray()
            val access = reader.access()
            val operations = requireNotNull(context.getSystemService(AppOpsManager::class.java))
            val mode = if (Build.VERSION.SDK_INT >= 29) {
                operations.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
            } else {
                @Suppress("DEPRECATION")
                operations.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
            }
            val signals = reader.read(from, to)
            record(JSONObject().put("phase", phase).put("uid", Process.myUid())
                .put("query_start", from).put("query_end", to).put("queried_at", System.currentTimeMillis())
                .put("elapsed_ms", SystemClock.elapsedRealtime()).put("permission", access).put("appops", mode)
                .put("raw", raw).put("signals", if (signals == null) JSONObject.NULL else signalsJson(signals)))
            assertEquals("granted", access)
            return signals
        }
        val cursor = UsageCaptureCursor(aggregation) { from, to ->
            query("production", from, to).also { productionBatch = it.orEmpty() }
        }
        val workEnd = start + 4 * WINDOW_MS
        fun poll() {
            val now = System.currentTimeMillis()
            val before = aggregation.cursor
            val observed = cursor.observedThrough
            assertTrue("Unavailable SDK query is not zero use", cursor.collect(now, workEnd))
            val newlyPublishedBehindQuery = productionBatch.filter { it !in productionSeen && it.at < observed }
            productionSeen.addAll(productionBatch)
            committed.addAll(productionBatch.filter { it.at >= before && it.at < aggregation.cursor })
            val referenceEnd = minOf(System.currentTimeMillis() - USAGE_QUERY_MARGIN_MS, workEnd)
            if (referenceEnd > start) {
                val reference = query("test_reference", start, referenceEnd)
                assertNotNull(reference)
                referenceSeen.addAll(reference!!)
            }
            record(JSONObject().put("phase", "cursor").put("observed_before", observed)
                .put("observed_through", cursor.observedThrough).put("settled_before", before)
                .put("settled_through", aggregation.cursor).put("late_to_observed", signalsJson(newlyPublishedBehindQuery)))
        }
        fun settingsVisit(signals: Collection<UsageSignal>): Pair<UsageSignal, UsageSignal>? {
            val entered = signals.filter { it.kind == SignalKind.RESUME && it.app == "com.android.settings" }.minByOrNull { it.at } ?: return null
            val exited = signals.filter { it.kind == SignalKind.PAUSE && it.app == entered.app && it.at > entered.at }.minByOrNull { it.at } ?: return null
            return entered to exited
        }
        var recordedFinal = false
        fun finishAndRecord(finishAt: Long) {
            if (recordedFinal) return
            cursor.finish(finishAt)
            val aggregate = JSONArray()
            rows.forEach { row ->
                val categories = JSONArray()
                row.categories.forEach { (category, usage) -> categories.put(JSONObject().put("category", category)
                    .put("duration_ms", usage.milliseconds).put("openings", usage.openings)) }
                aggregate.put(JSONObject().put("start", row.start).put("end", row.end).put("categories", categories)
                    .put("unobserved", row.unobserved).put("idle", row.idle).put("excluded", row.excluded))
            }
            record(JSONObject().put("phase", "aggregate").put("capture_start", start).put("capture_end", finishAt)
                .put("rows", aggregate).put("committed", signalsJson(committed)))
            recordedFinal = true
        }
        var passed = false
        try {
            // Complete real foreground transitions, entirely after the capture start.
            // No boot-history readiness query and no synthetic events.
            val home = "am start -W -a android.intent.action.MAIN -c android.intent.category.HOME"
            shell(home)
            SystemClock.sleep(2_000)
            val launched = shell("am start -W -a ${Settings.ACTION_SETTINGS}")
            assertFalse("Settings could not start", launched.contains("Error:"))
            SystemClock.sleep(2_000)
            poll()
            shell(home)
            SystemClock.sleep(2_000)
            val visitEnd = System.currentTimeMillis()
            val deadline = visitEnd + USAGE_REPLAY_MS + USAGE_QUERY_MARGIN_MS + 2 * USAGE_POLL_MS
            do {
                poll()
                val visit = settingsVisit(referenceSeen)
                if (visit != null && aggregation.cursor > maxOf(visitEnd, visit.second.at)) break
                assertTrue("Live Settings visit did not settle within the production replay bound; see usage-$run.jsonl",
                    System.currentTimeMillis() < deadline)
                SystemClock.sleep(USAGE_POLL_MS)
            } while (true)
            val finishAt = System.currentTimeMillis()
            finishAndRecord(finishAt)
            val visit = settingsVisit(referenceSeen)!!
            assertTrue("Production cursor lost a real Settings resume", visit.first in committed)
            assertTrue("Production cursor lost a real Settings pause", visit.second in committed)
            assertTrue(rows.sumOf { it.categories["unknown"]?.milliseconds ?: 0 } >= visit.second.at - visit.first.at)
            assertTrue(rows.sumOf { it.categories["unknown"]?.openings ?: 0 } > 0)
            rows.forEach { assertEquals(it.end - it.start, it.unobserved + it.idle + it.excluded + it.categories.values.sumOf { c -> c.milliseconds }) }
            rows.zipWithNext().forEach { (a, b) -> assertEquals(a.end, b.start) }
            assertEquals(finishAt - start, rows.sumOf { it.end - it.start })
            assertTrue("Historical events must not become pre-focus metrics", rows.all { it.start >= start })
            record(JSONObject().put("phase", "result").put("passed", true))
            passed = true
        } finally {
            if (!passed) {
                finishAndRecord(System.currentTimeMillis())
                record(JSONObject().put("phase", "result").put("passed", false))
            }
        }
    }

    @Test fun foregroundCaptureHonorsPauseAndRevokedPermission() {
        assertEquals(true, start()["running"])
        call { runtime.waitForConsent() }
        assertEquals(false, call { runtime.status(owner) }["running"])
        assertEquals(true, runtime.serviceRunning)
        val renewed = call { runtime.configure(owner, "00000000-0000-4000-8000-000000000001", System.currentTimeMillis() + 300_000, true, false) }
        assertEquals(true, renewed["running"])
        val paused = call { runtime.pause(owner, true) }
        assertEquals(false, paused["running"])
        assertEquals(true, paused["paused"])
        val retry = call { runtime.configure(owner, "00000000-0000-4000-8000-000000000001", System.currentTimeMillis() + 60_000, true, true) }
        assertEquals(false, retry["running"])
        assertEquals("paused", retry["state"])
        val version = (retry["pause_version"] as Number).toLong()
        // An old grant response must not override a newer revocation guard.
        call { runtime.pause(owner, true) }
        assertEquals(true, call { runtime.pause(owner, false, version) }["paused"])
        val latest = call { runtime.status(owner) }
        call { runtime.pause(owner, false, (latest["pause_version"] as Number).toLong()) }
        start()
        shell("appops set ${context.packageName} GET_USAGE_STATS ignore")
        val revoked = call { runtime.status(owner) }
        assertEquals("denied", revoked["permission"])
        assertEquals(false, revoked["running"])
    }

    @Test fun successfulReaderAndLeaseDiagnosticsArePrivateAndOwnerScoped() {
        start()
        SystemClock.sleep(2500)
        val state = call { runtime.collect(); runtime.status(owner) }
        assertNotNull(state["last_read_success_ms"])
        assertTrue((state["last_read_event_count"] as Number).toInt() >= 0)
        assertEquals(true, state["lease_valid"])
        assertTrue((state["lease_remaining_ms"] as Number).toLong() in 1..120_000)
        val foreign = call { runtime.status("foreign-owner") }
        assertFalse(foreign.containsKey("last_read_success_ms"))
        assertFalse(state.toString().contains(context.packageName))
        assertFalse(state.toString().contains("UsageCaptureTestActivity"))
        call { runtime.waitForConsent() }
        assertEquals(false, call { runtime.status(owner) }["lease_valid"])
        val switched = call { runtime.pause("new-owner", true) }
        assertFalse(switched.containsKey("last_read_success_ms"))
        assertNull(switched["lease_confirmed_at_ms"])
    }

    @Test fun noConsentAndBackgroundStartRemainStopped() {
        allow(); launch()
        assertEquals(false, call { runtime.configure("owner-other", null, null, false, true) }["running"])
        val state = call { runtime.configure("owner-other", "00000000-0000-4000-8000-000000000001", System.currentTimeMillis() + 60_000, true, false) }
        assertEquals(false, state["running"])
        assertEquals("waiting_foreground", state["state"])
    }

    @Test fun aggregatePersistenceIsPrivateOwnerScopedAndContextCanBeInvalidated() {
        val name = "eunora_usage_instrumented"
        context.deleteSharedPreferences(name)
        val store = UsageWindowStore(context, name)
        store.bind("first")
        val now = System.currentTimeMillis()
        store.append(UsageWindow(now - 60_000, now, "focus", mapOf("video" to CategoryUsage(30_000, 1)), 30_000, 0, 0), now)
        val recreated = UsageWindowStore(context, name)
        val snapshot = recreated.snapshot("first", now)
        assertEquals(1, (snapshot["windows"] as List<*>).size)
        val text = snapshot.toString()
        assertFalse(text.contains("com.google.android.youtube"))
        assertFalse(text.contains("package_name"))
        recreated.invalidateContextAfter(now - 1)
        assertNull(((recreated.snapshot("first", now)["windows"] as List<*>).single() as Map<*, *>)["focus_session_id"])
        recreated.bind("second")
        assertTrue((recreated.snapshot("first", now)["windows"] as List<*>).isEmpty())
        assertTrue((recreated.snapshot("second", now)["windows"] as List<*>).isEmpty())
        context.deleteSharedPreferences(name)
    }
}
