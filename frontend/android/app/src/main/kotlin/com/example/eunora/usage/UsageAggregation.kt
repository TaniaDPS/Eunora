package com.example.eunora.usage

const val USAGE_TAXONOMY = "categories-provisional-v1"
const val USAGE_MAPPING = "android-app-categories-v1"
const val WINDOW_MS = 60_000L

/** A provisional local catalogue, never a claim about the user's intention. */
object UsageCategories {
    private val known = mapOf(
        "com.google.android.youtube" to "video",
        "com.netflix.mediaclient" to "video",
        "com.zhiliaoapp.musically" to "video",
        "com.zhiliaoapp.musically.go" to "video",
        "com.tiktok.lite.go" to "video",
        "com.ss.android.ugc.tiktok.lite" to "video",
        "com.instagram.android" to "social",
        "com.instagram.lite" to "social",
        "com.facebook.katana" to "social",
        "com.reddit.frontpage" to "social",
        "com.twitter.android" to "social",
        "com.whatsapp" to "communication",
        "org.telegram.messenger" to "communication",
        "com.google.android.gm" to "communication",
        "com.microsoft.office.outlook" to "communication",
        "com.google.android.apps.messaging" to "communication",
        "com.spotify.music" to "entertainment",
        // Additional apps used frequently in testing and daily routines.
        "com.discord" to "communication",
        "us.zoom.videomeetings" to "communication",
        "tv.twitch.android.app" to "video",
        "com.valvesoftware.android.steam.community" to "entertainment",
        "com.google.android.calculator" to "study",
        "com.sec.android.app.popupcalculator" to "study",
        "com.inacap.push" to "study",
        "com.github.android" to "work",
        "com.figma.mirror" to "work",
        "com.google.android.calendar" to "work",
        "com.samsung.android.calendar" to "work",
        "com.google.android.keep" to "work",
        "com.samsung.android.app.notes" to "work",
        "com.google.android.apps.recorder" to "other",
        "com.sec.android.app.voicenote" to "other",
        "com.android.chrome" to "other",
        "com.google.android.googlequicksearchbox" to "other",
        "com.sec.android.gallery3d" to "other",
        "com.google.android.apps.photos" to "other",
        "com.mercadolibre" to "other",
        "cl.wom.transformacion.appwommobile" to "other",
        "cl.bancoestado.app" to "other",
        "com.ubercab" to "other",
        "com.alibaba.aliexpresshd" to "other",
    )
    fun category(packageName: String): String = known[packageName] ?: "unknown"
}

enum class SignalKind { RESUME, PAUSE, SCREEN_ON, SCREEN_OFF, LOCK, UNLOCK, STARTUP, SHUTDOWN, OWN_FULLSCREEN }

/** Package and activity identifiers exist only in memory on this device. */
data class UsageSignal(val at: Long, val kind: SignalKind, val app: String = "", val instance: String = "")
data class CategoryUsage(var milliseconds: Long = 0, var openings: Int = 0)
data class UsageWindow(
    val start: Long,
    val end: Long,
    val focusId: String?,
    val categories: Map<String, CategoryUsage>,
    val unobserved: Long,
    val idle: Long,
    val excluded: Long,
    val contextKnown: Boolean = true,
    val captureContext: String? = null,
)

/** Half-open windows, disjoint durations, no raw event persistence. */
class UsageAggregation(
    start: Long,
    private val ownPackage: String,
    // SDK capability only; actual own fullscreen evidence arrives separately.
    private val multiResume: Boolean,
    private val focusId: String?,
    private val emit: (UsageWindow) -> Unit,
) {
    var cursor = start
        private set
    private var beginning = start
    private var boundary = (start / WINDOW_MS + 1) * WINDOW_MS
    private var categories = linkedMapOf<String, CategoryUsage>()
    private data class ActivityState(val app: String, val resumedAt: Long)
    private val active = linkedMapOf<String, ActivityState>()
    private var ownAnchor = false
    private var initialDeviceState: Pair<Boolean, Boolean>? = null
    private var ambiguitySince: Long? = null
    private var interactive: Boolean? = null
    private var locked = false
    private var lastForeground: String? = null
    private var shutdown = false
    private var unobserved = 0L
    private var idle = 0L
    private var excluded = 0L

    fun seedOwnActivity(interactiveNow: Boolean, lockedNow: Boolean, ownForeground: Boolean = true) {
        initialDeviceState = interactiveNow to lockedNow
        interactive = interactiveNow
        locked = lockedNow
        if (!interactiveNow || lockedNow) active.clear()
        if (ownForeground && interactiveNow && !lockedNow) {
            active.clear()
            active["own"] = ActivityState(ownPackage, cursor)
            ownAnchor = true
            lastForeground = ownPackage
        }
        splitCoverage()
    }

    /** Initial history reconstructs state only, not time, openings or persisted events. */
    fun restoreBeforeStart(signals: List<UsageSignal>) {
        if (ownAnchor) return
        active.clear()
        interactive = null
        locked = false
        lastForeground = null
        shutdown = false
        signals.filter { it.at < cursor }.sortedBy { it.at }.forEach { apply(it, false) }
        initialDeviceState?.let { (interactiveNow, lockedNow) ->
            interactive = interactiveNow
            locked = lockedNow
        }
        if (interactive == false || locked) active.clear()
        lastForeground = active.values.map { it.app }.toSet().singleOrNull()
        splitCoverage()
    }

    /** A late close can end an older candidate, never a newer resume of that activity. */
    fun reconcileClosures(signals: List<UsageSignal>, late: Boolean = true): Int {
        var removed = 0
        for (signal in signals) {
            if (signal.kind != SignalKind.PAUSE) continue
            val keys = listOf(signal.instance.ifEmpty { signal.app }) +
                if (signal.app == ownPackage) listOf("own") else emptyList()
            for (key in keys) {
                val candidate = active[key] ?: continue
                if (candidate.app == signal.app &&
                    (candidate.resumedAt < signal.at || (!late && candidate.resumedAt == signal.at))) {
                    active.remove(key)
                    removed++
                }
            }
        }
        splitCoverage()
        return removed
    }

    fun diagnostics(): Map<String, Any?> {
        val packages = active.values.map { it.app }.toSet()
        return mapOf("reconstruction_state" to when {
            interactive == false || locked -> "idle"
            interactive == null || packages.isEmpty() -> "unobserved"
            packages.size > 1 -> "ambiguous"
            packages.single() == ownPackage -> "excluded"
            else -> "observed"
        }, "active_candidate_count" to packages.size, "ambiguity_since_ms" to ambiguitySince)
    }

    fun accept(signal: UsageSignal) {
        if (signal.at < cursor) return
        advance(signal.at)
        apply(signal, true)
    }

    private fun apply(signal: UsageSignal, countOpening: Boolean) {
        when (signal.kind) {
            SignalKind.RESUME -> {
                if (shutdown) return
                if (signal.app.isEmpty()) return
                if (!multiResume) active.clear()
                // Explicit screen-off/lock evidence takes precedence over a resume.
                if (interactive == null) interactive = true
                if (signal.app == ownPackage) active.remove("own")
                active[signal.instance.ifEmpty { signal.app }] = ActivityState(signal.app, signal.at)
                val packages = active.values.map { it.app }.toSet()
                splitCoverage()
                if (interactive == true && !locked && packages.size == 1 && lastForeground != signal.app) {
                    if (countOpening && signal.app != ownPackage) {
                        categories.getOrPut(UsageCategories.category(signal.app)) { CategoryUsage() }.openings++
                    }
                    lastForeground = signal.app
                }
            }
            SignalKind.PAUSE -> {
                reconcileClosures(listOf(signal), late = false)
            }
            SignalKind.OWN_FULLSCREEN -> {
                if (interactive != false && !locked && !shutdown) {
                    active.clear()
                    active["own"] = ActivityState(ownPackage, signal.at)
                    interactive = true
                    lastForeground = ownPackage
                }
            }
            SignalKind.SCREEN_OFF -> { interactive = false; active.clear(); lastForeground = null }
            SignalKind.SCREEN_ON -> { if (interactive != true) active.clear(); interactive = true }
            SignalKind.LOCK -> { locked = true; active.clear(); lastForeground = null }
            SignalKind.UNLOCK -> { if (locked) active.clear(); locked = false }
            SignalKind.STARTUP, SignalKind.SHUTDOWN -> {
                shutdown = signal.kind == SignalKind.SHUTDOWN
                active.clear()
                interactive = null
                lastForeground = null
            }
        }
        splitCoverage()
    }

    fun advance(end: Long) {
        require(end >= cursor)
        while (cursor < end) {
            val until = minOf(end, boundary)
            val duration = until - cursor
            val packages = active.values.map { it.app }.toSet()
            splitCoverage()
            when {
                interactive == false || locked -> idle += duration
                interactive == null || packages.size != 1 -> unobserved += duration
                packages.single() == ownPackage -> excluded += duration
                else -> categories.getOrPut(UsageCategories.category(packages.single())) { CategoryUsage() }.milliseconds += duration
            }
            cursor = until
            if (cursor == boundary) flush()
        }
    }

    private fun splitCoverage() {
        val packages = active.values.map { it.app }.toSet()
        val unknown = interactive != false && !locked && (interactive == null || packages.size != 1)
        ambiguitySince = if (interactive != false && !locked && packages.size > 1) ambiguitySince ?: cursor else null
        // Never reconstruct a category inside an ambiguous interval.
        if (cursor > beginning && (unobserved > 0) != unknown) flush()
    }

    fun flush() {
        if (cursor <= beginning) return
        emit(UsageWindow(beginning, cursor, focusId, categories.mapValues { (_, value) -> value.copy() }, unobserved, idle, excluded))
        beginning = cursor
        boundary = (cursor / WINDOW_MS + 1) * WINDOW_MS
        categories = linkedMapOf()
        unobserved = 0
        idle = 0
        excluded = 0
    }

    fun advanceUnobserved(end: Long) {
        active.clear()
        interactive = null
        locked = false
        lastForeground = null
        advance(end)
    }
}

fun clockDiscontinuous(wallDelta: Long, elapsedDelta: Long): Boolean =
    elapsedDelta < 0 || kotlin.math.abs(wallDelta - elapsedDelta) > 2_000L
