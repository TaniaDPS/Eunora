package com.example.eunora.usage

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.os.Build
import android.os.Process
import android.os.UserManager

class AndroidUsageReader(
    private val context: Context,
    private val observe: ((Long, Int, String) -> Unit)? = null,
) {
    var lastError: String? = null
        private set
    fun resetDiagnostics() { lastError = null }
    fun access(): String {
        if (!context.getSystemService(UserManager::class.java).isUserUnlocked) return "locked"
        val operations = context.getSystemService(AppOpsManager::class.java) ?: return "unavailable"
        val mode = if (Build.VERSION.SDK_INT >= 29) {
            operations.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        } else {
            @Suppress("DEPRECATION")
            operations.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        }
        return if (mode == AppOpsManager.MODE_ALLOWED) "granted" else "denied"
    }

    /** null is absence of coverage, never evidence of zero use. */
    fun read(start: Long, end: Long): List<UsageSignal>? {
        lastError = null
        if (access() != "granted") { lastError = "permission_unavailable"; return null }
        if (start >= end || end - start > 86_400_000L) { lastError = "invalid_range"; return null }
        val manager = context.getSystemService(UsageStatsManager::class.java) ?: return null
        val events = try { manager.queryEvents(start, end) } catch (_: RuntimeException) {
            lastError = "query_failed"; return null
        } ?: run { lastError = "query_unavailable"; return null }
        val output = mutableListOf<UsageSignal>()
        val event = UsageEvents.Event()
        var count = 0
        while (events.hasNextEvent()) {
            if (++count > 50_000) { lastError = "event_limit"; return null }
            events.getNextEvent(event)
            // Optional in-process test observation; production has no observer or raw logging.
            observe?.invoke(event.timeStamp, event.eventType, event.packageName.orEmpty())
            if (event.timeStamp < start || event.timeStamp >= end) continue
            val kind = when (event.eventType) {
                1 -> SignalKind.RESUME // MOVE_TO_FOREGROUND / ACTIVITY_RESUMED
                2 -> SignalKind.PAUSE  // MOVE_TO_BACKGROUND / ACTIVITY_PAUSED
                23 -> SignalKind.PAUSE // ACTIVITY_STOPPED also ends visibility
                15 -> SignalKind.SCREEN_ON
                16 -> SignalKind.SCREEN_OFF
                17 -> SignalKind.LOCK
                18 -> SignalKind.UNLOCK
                26 -> SignalKind.SHUTDOWN
                27 -> SignalKind.STARTUP
                else -> continue
            }
            val app = event.packageName ?: ""
            // The public SDK exposes the activity class, not an instance identifier.
            val instance = "$app:${event.className.orEmpty()}"
            output.add(UsageSignal(event.timeStamp, kind, app, instance))
        }
        // Equal-time signals retain their platform order.
        return output.sortedBy { it.at }
    }
}
