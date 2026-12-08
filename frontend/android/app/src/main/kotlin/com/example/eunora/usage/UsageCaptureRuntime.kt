package com.example.eunora.usage

import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.PowerManager
import android.os.SystemClock

data class CapturePolicy(val owner: String, val focusId: String?, val workEnd: Long)

/** A single serial worker shared by the activity and its visible focus service. */
class UsageCaptureRuntime private constructor(private val context: Context) {
    companion object {
        @Volatile private var instance: UsageCaptureRuntime? = null
        fun focusBoundaryIfActive(owner: String, focusId: String, at: Long) {
            instance?.focusBoundary(owner, focusId, at)
        }
        fun focusWorkStartedIfActive(owner: String, at: Long) {
            instance?.stopGeneralAtWorkStart(owner, at)
        }
        fun get(context: Context): UsageCaptureRuntime = instance ?: synchronized(this) {
            instance ?: UsageCaptureRuntime(context.applicationContext).also { instance = it }
        }
    }
    private val thread = HandlerThread("eunora-usage").apply { start() }
    val worker = Handler(thread.looper)
    private val main = Handler(context.mainLooper)
    private val reader = AndroidUsageReader(context)
    private val store = UsageWindowStore(context)
    private var policy: CapturePolicy? = null
    private var aggregation: UsageAggregation? = null
    private var captureCursor: UsageCaptureCursor? = null
    private val lease = UsageCaptureLease()
    @Volatile var onConfirmationNeeded: (() -> Unit)? = null
    @Volatile var onBackgroundTick: (() -> Unit)? = null
    private var wall = System.currentTimeMillis()
    private var elapsed = SystemClock.elapsedRealtime()
    private var reason = "no_active_focus"
    private val synthetic = mutableListOf<UsageSignal>()
    private var ownSignal: UsageSignal? = null
    private var lastDiagnostics = emptyMap<String, Any?>()
    private var lastLeaseConfirmation: Long? = null
    @Volatile var generation = 0L
        private set
    @Volatile var generalActive = false
        private set
    @Volatile var serviceRunning = false
        private set

    fun dispatch(action: () -> Map<String, Any?>, complete: (Map<String, Any?>?, Exception?) -> Unit) {
        worker.post {
            try { val value = action(); main.post { complete(value, null) } }
            catch (error: Exception) {
                runCatching { stop("storage_or_platform_error", System.currentTimeMillis()) }
                main.post { complete(null, error) }
            }
        }
    }

    fun status(owner: String?): Map<String, Any?> {
        val now = System.currentTimeMillis()
        val access = reader.access()
        if (!store.healthy) reason = "storage_or_platform_error"
        if (policy != null && access != "granted") stop(access, now)
        if (generalActive && !generalNoticeAllowed()) stop("notification_required", now)
        if (policy != null && lease.expired(SystemClock.elapsedRealtime())) {
            if (generalActive) stop("confirmation_required", now) else waitForConsent()
        }
        if (policy != null && now >= policy!!.workEnd) stop("no_active_focus", policy!!.workEnd)
        val matching = owner == null || owner == store.owner
        return mapOf("permission" to access, "state" to if (matching) reason else "profile_changed",
            "running" to (matching && serviceRunning && policy != null && aggregation != null), "taxonomy_version" to USAGE_TAXONOMY,
            "mapping_version" to USAGE_MAPPING,
            "capture_context" to policy?.let { if (it.focusId == null) "general_usage_v1" else "focus_work_v1" }) + if (owner == null || !matching) emptyMap() else
            store.snapshot(owner, now) + (captureCursor?.diagnostics() ?: lastDiagnostics) + mapOf(
                "reader_error" to reader.lastError,
                "lease_confirmed_at_ms" to lastLeaseConfirmation,
                "lease_remaining_ms" to lease.remaining(SystemClock.elapsedRealtime()),
                "lease_valid" to (policy != null && aggregation != null && !lease.expired(SystemClock.elapsedRealtime())),
            )
    }

    fun configure(owner: String, focusId: String?, workEnd: Long?, allowed: Boolean, foreground: Boolean, ownExclusive: Boolean = foreground, generalUsage: Boolean = false): Map<String, Any?> {
        val now = System.currentTimeMillis()
        if (!store.healthy) { stop("storage_or_platform_error", now); return status(owner) }
        if (owner != store.owner) {
            stop("profile_changed", now); store.bind(owner)
            lastDiagnostics = emptyMap(); lastLeaseConfirmation = null
            reader.resetDiagnostics()
        }
        val general = generalUsage && focusId == null && workEnd == null
        if (!allowed || (!general && (focusId == null || workEnd == null || workEnd <= now))) {
            stop(if (allowed) "no_active_focus" else "consent_required", now)
            return status(owner)
        }
        if (general && !generalNoticeAllowed()) { stop("notification_required", now); return status(owner) }
        val access = reader.access()
        if (access != "granted") { stop(access, now); return status(owner) }
        // general is sent only with fresh expanded consent, server capability,
        // and no pending revocation. Never clear the new revocation guard here.
        if (general) store.recoverLegacyPause()
        if (store.paused) { stop("paused", now); return status(owner) }
        if (now < store.lastEnd) { stop("clock_changed", now); return status(owner) }
        val next = CapturePolicy(owner, focusId, minOf(workEnd ?: Long.MAX_VALUE, now + 86_400_000L))
        if (policy?.owner != owner || policy?.focusId != focusId || aggregation == null) {
            if (serviceRunning && policy?.owner == owner) {
                // Close the old partition before opening a new one; keep the visible service.
                captureCursor?.finish(minOf(now, policy?.workEnd ?: now))
                if ((aggregation?.cursor ?: 0L) > now) store.invalidateContextAfter(now)
                synthetic.clear()
                lease.clear()
            } else { stop("changing_context", now) }
            policy = next
            lastDiagnostics = emptyMap()
            aggregation = UsageAggregation(now, context.packageName, Build.VERSION.SDK_INT >= 29, focusId) {
                store.append(it.copy(captureContext = if (general) "general_usage_v1" else null), System.currentTimeMillis())
            }.also {
                it.seedOwnActivity(context.getSystemService(PowerManager::class.java).isInteractive,
                    context.getSystemService(KeyguardManager::class.java).isKeyguardLocked, ownExclusive)
            }
            captureCursor = UsageCaptureCursor(aggregation!!, general, reader::read)
            ownSignal?.let { synthetic.add(it) }
            wall = now
            elapsed = SystemClock.elapsedRealtime()
        } else { policy = next }
        generalActive = general
        lease.confirm(SystemClock.elapsedRealtime())
        lastLeaseConfirmation = now
        if (!serviceRunning) {
            if (!foreground) { stop("waiting_foreground", now); return status(owner) }
            reason = "starting"
            main.post {
                try {
                    val intent = Intent(context, UsageCaptureService::class.java)
                        .putExtra("generation", generation)
                    if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
                } catch (_: RuntimeException) {
                    worker.post { stop("background_unavailable", System.currentTimeMillis()) }
                }
            }
        } else { reason = "capturing" }
        if (serviceRunning) main.post { UsageCaptureService.refreshStandaloneNotice() }
        return status(owner)
    }

    /** A native timer boundary closes only the matching capture lease. Never starts capture. */
    fun focusBoundary(owner: String, focusId: String, at: Long) {
        worker.post {
            if (policy?.owner == owner && policy?.focusId == focusId) {
                stop("no_active_focus", at)
            }
        }
    }

    private fun generalNoticeAllowed(): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < 26 ||
            manager.getNotificationChannel(com.example.eunora.focus.FocusOngoingService.NOTIFICATION_CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun stopGeneralAtWorkStart(owner: String, at: Long) {
        worker.post {
            if (policy?.owner == owner && generalActive) stop("changing_context", at)
        }
    }

    fun pause(owner: String, paused: Boolean, expectedVersion: Long? = null): Map<String, Any?> {
        if (owner != store.owner) {
            stop("profile_changed", System.currentTimeMillis()); store.bind(owner)
            lastDiagnostics = emptyMap(); lastLeaseConfirmation = null
            reader.resetDiagnostics()
        }
        if (!paused && expectedVersion != store.pauseVersion) return status(owner)
        store.setPaused(paused)
        if (paused) stop("paused", System.currentTimeMillis())
        return status(owner)
    }

    fun forget(owner: String): Map<String, Any?> {
        if (store.owner == owner) {
            stop("profile_deleted", System.currentTimeMillis())
            store.forget(owner)
            lastDiagnostics = emptyMap(); lastLeaseConfirmation = null
            reader.resetDiagnostics()
        }
        return status(owner)
    }

    fun stop(state: String, at: Long): Map<String, Any?> {
        val current = aggregation
        val currentCursor = captureCursor
        lastDiagnostics = currentCursor?.diagnostics() ?: lastDiagnostics
        val cutoff = minOf(at, policy?.workEnd ?: at)
        aggregation = null
        captureCursor = null
        policy = null
        generalActive = false
        synthetic.clear()
        generation++
        serviceRunning = false
        lease.clear()
        reason = state
        try {
            if (current != null) {
                currentCursor?.finish(cutoff) ?: current.flush()
                lastDiagnostics = currentCursor?.diagnostics() ?: lastDiagnostics
                if (current.cursor > at) store.invalidateContextAfter(at)
            }
        } finally { main.post { context.stopService(Intent(context, UsageCaptureService::class.java)) } }
        return mapOf("state" to state)
    }

    /** Keep the user-started focus service, but query no usage until a fresh grant. */
    fun waitForConsent(): Map<String, Any?> {
        val current = aggregation
        val currentCursor = captureCursor
        lastDiagnostics = currentCursor?.diagnostics() ?: lastDiagnostics
        aggregation = null
        captureCursor = null
        synthetic.clear()
        lease.clear()
        reason = "confirmation_required"
        if (current != null) {
            currentCursor?.finish(minOf(System.currentTimeMillis(), policy?.workEnd ?: Long.MAX_VALUE)) ?: current.flush()
            lastDiagnostics = currentCursor?.diagnostics() ?: lastDiagnostics
        }
        return mapOf("state" to reason, "running" to false)
    }

    fun serviceStarted(token: Long) { worker.post {
        runCatching { if (policy == null) stop(reason, System.currentTimeMillis()) else if (token == generation) { serviceRunning = true; reason = "capturing"; collect() } }
            .onFailure { runCatching { stop("storage_or_platform_error", System.currentTimeMillis()) } }
    } }
    fun serviceStopped(token: Long) { worker.post { runCatching { if (token == generation) { serviceRunning = false; if (policy != null) stop("service_stopped", System.currentTimeMillis()) } } } }
    fun permissionChanged() { worker.post { runCatching { if (reader.access() != "granted") stop("denied", System.currentTimeMillis()) } } }

    fun screen(kind: SignalKind) {
        worker.post {
            if (aggregation != null) synthetic.add(UsageSignal(System.currentTimeMillis(), kind))
        }
    }

    /** Own activity callbacks are direct evidence, not guesses about external windows. */
    fun ownActivity(resumed: Boolean, exclusive: Boolean, activityClass: String) {
        val at = System.currentTimeMillis()
        worker.post {
            val kind = if (!resumed) SignalKind.PAUSE else if (exclusive) SignalKind.OWN_FULLSCREEN else SignalKind.RESUME
            val signal = UsageSignal(at, kind, context.packageName, "${context.packageName}:$activityClass")
            ownSignal = signal
            if (aggregation != null) synthetic.add(signal)
        }
    }

    fun collect() {
        val active = policy ?: return
        val now = System.currentTimeMillis()
        val tick = SystemClock.elapsedRealtime()
        if (!serviceRunning) return
        if (now < active.workEnd && lease.confirmationDue(tick)) {
            main.post { onConfirmationNeeded?.invoke() }
        }
        if (aggregation == null && now >= active.workEnd) { stop("no_active_focus", active.workEnd); return }
        val accumulator = aggregation ?: return
        if (clockDiscontinuous(now - wall, tick - elapsed)) { stop("clock_changed", accumulator.cursor); return }
        wall = now
        elapsed = tick
        if (lease.expired(tick)) {
            if (generalActive) stop("confirmation_required", now) else waitForConsent()
            return
        }
        if (reader.access() != "granted") { stop(reader.access(), now); return }
        if (generalActive && !generalNoticeAllowed()) { stop("notification_required", now); return }
        val cursor = captureCursor ?: return
        if (!cursor.collect(now, active.workEnd, synthetic)) { stop("unavailable", now); return }
        synthetic.removeAll { it.at < accumulator.cursor }
        if (now >= active.workEnd) stop("no_active_focus", active.workEnd)
        else {
            // The visible Android service drives uploads even when Flutter's UI
            // is paused. No credentials or raw events cross this callback.
            main.post { if (serviceRunning) onBackgroundTick?.invoke() }
        }
    }
}
