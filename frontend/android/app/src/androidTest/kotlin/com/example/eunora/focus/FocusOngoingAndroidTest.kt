package com.example.eunora.focus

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
                waitUntil { notice()?.extras?.getString("android.title") == "Enfoque en curso" }
                assertEquals(deadline, notice()?.`when`)
                assertEquals(true, call(scenario, "pending", mapOf("owner" to "test-api#late-profile"))["applied"])
                assertNotNull(notice())
                assertEquals(true, call(scenario, "sync", args + ("paused" to true))["applied"])
                waitUntil { notice()?.extras?.getString("android.title") == "Enfoque en pausa" }
                assertEquals(true, call(scenario, "pending", mapOf("owner" to "test-api#late-profile"))["applied"])
                assertEquals(true, call(scenario, "sync", args + ("end" to deadline))["applied"])
                waitUntil { notice()?.extras?.getString("android.title") == "Enfoque en curso" }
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
                assertEquals("Enfoque en curso", manager.activeNotifications.first { it.id == 86 }.notification.extras.getString("android.title"))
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
}
