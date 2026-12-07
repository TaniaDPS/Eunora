package com.example.eunora.focus

import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.os.ParcelFileDescriptor
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.lifecycle.Lifecycle
import com.example.eunora.MainActivity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterView
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class FocusOngoingAndroidTest {
    private fun waitUntil(condition: () -> Boolean) {
        val until = SystemClock.elapsedRealtime() + 20_000
        while (!condition() && SystemClock.elapsedRealtime() < until) SystemClock.sleep(25)
        assertTrue(condition())
    }

    private fun waitForFlutter(scenario: ActivityScenario<MainActivity>) {
        lateinit var activity: MainActivity
        scenario.onActivity { activity = it }
        waitUntil { activity.findViewById<FlutterView>(FlutterActivity.FLUTTER_VIEW_ID)?.attachedFlutterEngine?.renderer?.isDisplayingFlutterUi == true }
        InstrumentationRegistry.getInstrumentation().waitForIdleSync()
    }

    private fun call(scenario: ActivityScenario<MainActivity>, method: String, args: Map<String, Any>): Map<*, *> {
        val done = CountDownLatch(1)
        var response: Any? = null
        var error: String? = null
        scenario.onActivity { activity ->
            activity.handleFocusNotice(MethodCall(method, args), object : MethodChannel.Result {
                override fun success(result: Any?) { response = result; done.countDown() }
                override fun error(code: String, message: String?, details: Any?) { error = code; done.countDown() }
                override fun notImplemented() { error = "not_implemented"; done.countDown() }
            })
        }
        assertTrue("Native channel did not acknowledge $method", done.await(20, TimeUnit.SECONDS))
        assertNull(error)
        return response as Map<*, *>
    }

    @Test fun preparedNoticeAcceptsDelayedConfirmationAndResumeInBackground() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        fun shell(command: String) = ParcelFileDescriptor.AutoCloseInputStream(
            instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }
        if (Build.VERSION.SDK_INT >= 33) shell("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        shell("appops set ${context.packageName} POST_NOTIFICATION allow")
        val manager = context.getSystemService(NotificationManager::class.java)
        fun notice() = manager.activeNotifications.firstOrNull { it.id == 86 }?.notification
        val args = mapOf<String, Any>("owner" to "test-api#late-profile", "end" to System.currentTimeMillis() + 120_000,
            "phase" to "work", "paused" to false, "active" to true)
        try {
            ActivityScenario.launch(MainActivity::class.java).use { scenario ->
                waitForFlutter(scenario)
                assertEquals(true, call(scenario, "prepare", args)["applied"])
                // The service acknowledged startForeground; publication is asynchronous.
                waitUntil { notice()?.extras?.getString("android.title") == "Sincronizando enfoque" }
                instrumentation.runOnMainSync { assertFalse(FocusOngoingService.test()) }
                scenario.moveToState(Lifecycle.State.CREATED)
                val deadline = System.currentTimeMillis() + 180_000
                assertEquals(true, call(scenario, "sync", args + ("end" to deadline))["applied"])
                waitUntil { notice()?.extras?.getString("android.title") == "Sesión de enfoque" }
                assertEquals(deadline, notice()?.`when`)
                assertEquals(true, call(scenario, "pending", mapOf("owner" to "test-api#late-profile"))["applied"])
                assertNotNull(notice())
                assertEquals(true, call(scenario, "sync", args + ("paused" to true))["applied"])
                waitUntil { notice()?.extras?.getString("android.title") == "Sesión pausada" }
                assertEquals(true, call(scenario, "pending", mapOf("owner" to "test-api#late-profile"))["applied"])
                assertEquals(true, call(scenario, "sync", args + ("end" to deadline))["applied"])
                waitUntil { notice()?.extras?.getString("android.title") == "Sesión de enfoque" }
                // A different profile cannot update or take over a background service.
                assertEquals(false, call(scenario, "sync", args + ("owner" to "other-profile"))["applied"])
                assertEquals(true, call(scenario, "sync", mapOf("active" to false))["applied"])
                waitUntil { notice() == null }
                assertEquals(false, call(scenario, "prepare", args)["applied"])
                assertEquals(false, call(scenario, "sync", args)["applied"])
                assertNull(notice())
            }
        } finally { FocusOngoingService.stop(context); manager.cancel(87) }
    }

    @Test fun confirmedTimerAndExplicitTestNoticeSurviveBackgroundWithoutUsageConsent() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        fun shell(command: String) = ParcelFileDescriptor.AutoCloseInputStream(
            instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }
        if (Build.VERSION.SDK_INT >= 33) shell("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        shell("appops set ${context.packageName} POST_NOTIFICATION allow")
        val manager = context.getSystemService(NotificationManager::class.java)
        fun visible(id: Int) = manager.activeNotifications.any { it.id == id }
        fun await(condition: () -> Boolean) {
            val until = SystemClock.elapsedRealtime() + 20_000
            while (!condition() && SystemClock.elapsedRealtime() < until) SystemClock.sleep(25)
            assertTrue(condition())
        }
        try {
            ActivityScenario.launch(MainActivity::class.java).use { scenario ->
                lateinit var activity: MainActivity
                scenario.onActivity { activity = it }
                await { activity.findViewById<FlutterView>(FlutterActivity.FLUTTER_VIEW_ID)?.attachedFlutterEngine?.renderer?.isDisplayingFlutterUi == true }
                instrumentation.waitForIdleSync()
                scenario.onActivity {
                    val intent = Intent(it, FocusOngoingService::class.java)
                        .putExtra("owner", "test-api#test-profile")
                        .putExtra("end", System.currentTimeMillis() + 120_000)
                        .putExtra("phase", "work").putExtra("paused", false)
                    if (Build.VERSION.SDK_INT >= 26) it.startForegroundService(intent) else it.startService(intent)
                }
                await { visible(86) }
                assertEquals("Sesión de enfoque", manager.activeNotifications.first { it.id == 86 }.notification.extras.getString("android.title"))
                instrumentation.runOnMainSync { assertTrue(FocusOngoingService.test()) }
                scenario.moveToState(Lifecycle.State.CREATED)
                assertTrue(visible(86))
                await { visible(87) }
                assertTrue(visible(86))
                assertEquals("Prueba de aviso de enfoque", manager.activeNotifications.first { it.id == 87 }.notification.extras.getString("android.title"))
                FocusOngoingService.forget(context, "other-profile")
                assertTrue(visible(86))
                FocusOngoingService.forget(context, "test-api#test-profile")
                await { !visible(86) && !visible(87) }
            }
        } finally { FocusOngoingService.stop(context); manager.cancel(87) }
    }
    @Test fun nativeStageAlertsAndDecisionWhileBackgrounded() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        if (Build.VERSION.SDK_INT >= 33) ParcelFileDescriptor.AutoCloseInputStream(
            instrumentation.uiAutomation.executeShellCommand("pm grant ${context.packageName} android.permission.POST_NOTIFICATIONS")
        ).use { it.readBytes() }
        val owner = "test-api#auto-profile"
        val session = "foc05-device-test"
        val key = mapOf<String, Any>("owner" to owner, "session" to session)
        val manager = context.getSystemService(NotificationManager::class.java)
        fun alert(id: Int) = manager.activeNotifications.firstOrNull { it.id == id }?.notification
        fun title(id: Int) = alert(id)?.extras?.getString("android.title")
        val workId = FocusOngoingService.WORK_ALERT_ID
        val restId = FocusOngoingService.REST_ALERT_ID
        fun assertAudible(id: Int, channel: String) {
            val notification = alert(id) ?: error("Missing stage notification")
            assertEquals(0, notification.flags and Notification.FLAG_ONLY_ALERT_ONCE)
            val sound = if (Build.VERSION.SDK_INT >= 26) {
                assertEquals(channel, notification.channelId)
                val settings = manager.getNotificationChannel(channel)
                assertTrue(settings.importance >= NotificationManager.IMPORTANCE_DEFAULT)
                settings.sound
            } else {
                @Suppress("DEPRECATION")
                notification.sound
            }
            assertNotNull(sound)
            // The URI must actually resolve, not simply be non-null.
            context.contentResolver.openInputStream(sound!!).use { stream ->
                assertNotNull(stream)
                assertTrue(stream!!.read() >= 0)
            }
        }
        try {
            ActivityScenario.launch(MainActivity::class.java).use { scenario ->
                waitForFlutter(scenario)
                // Suggestion quiet hours must not mute the user-started timer.
                val utcMinute = java.util.Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC"))
                val minute = utcMinute.get(java.util.Calendar.HOUR_OF_DAY) * 60 + utcMinute.get(java.util.Calendar.MINUTE)
                fun clock(value: Int): String {
                    val wrapped = (value + 1440) % 1440
                    return "%02d:%02d".format(java.util.Locale.ROOT, wrapped / 60, wrapped % 60)
                }
                assertEquals(true, call(scenario, "settings", mapOf(
                    "owner" to owner, "enabled" to true, "zone" to "UTC",
                    "start" to clock(minute - 10), "end" to clock(minute + 10)
                ))["applied"])
                val end = System.currentTimeMillis() + 4_000L
                assertEquals(true, call(scenario, "sync", key + mapOf(
                    "active" to true, "end" to end, "phase" to "work", "paused" to false,
                    "focus_ms" to 4_000L, "rest_ms" to 5_000L, "remaining" to 4_000L
                ))["applied"])
                scenario.moveToState(Lifecycle.State.CREATED)
                waitUntil { title(workId) == "Terminó tu bloque de enfoque" }
                assertAudible(workId, FocusOngoingService.WORK_ALERT_CHANNEL)
                assertNull(alert(restId))
                waitUntil { title(restId) == "Descanso finalizado" }
                assertAudible(restId, FocusOngoingService.REST_ALERT_CHANNEL)
                assertNull(alert(workId))
                assertEquals(listOf("Otro bloque", "Finalizar"), alert(restId)?.actions?.map { it.title.toString() })
                assertTrue(manager.activeNotifications.any { it.id == 86 })
                val journal = call(scenario, "journal", key)["events"] as List<*>
                assertEquals(listOf("start_rest", "end_rest", "pause"), journal.map { (it as Map<*, *>)["action"] })
                assertEquals(end, (journal[0] as Map<*, *>)["at"])
                assertEquals(end + 5_000L, (journal[1] as Map<*, *>)["at"])
                assertEquals(end + 5_000L, (journal[2] as Map<*, *>)["at"])
                SystemClock.sleep(1_000L)
                assertEquals(journal, call(scenario, "journal", key)["events"])
                assertEquals("resume", ((call(scenario, "journal", key + ("action" to "resume"))["events"] as List<*>).last() as Map<*, *>)["action"])
                waitUntil { alert(workId) == null && alert(restId) == null }
                // A repeated block must post fresh, audible notifications too.
                waitUntil { title(workId) == "Terminó tu bloque de enfoque" }
                assertAudible(workId, FocusOngoingService.WORK_ALERT_CHANNEL)
                waitUntil { title(restId) == "Descanso finalizado" }
                assertAudible(restId, FocusOngoingService.REST_ALERT_CHANNEL)
                assertNull(alert(workId))
                val finished = call(scenario, "journal", key + ("action" to "completed"))["events"] as List<*>
                assertEquals("completed", (finished.last() as Map<*, *>)["action"])
                waitUntil { alert(workId) == null && alert(restId) == null }
                SystemClock.sleep(1_000L)
                assertNull(alert(workId))
                assertNull(alert(restId))
            }
        } finally { FocusOngoingService.stop(context); manager.cancel(workId); manager.cancel(restId) }
    }

}
