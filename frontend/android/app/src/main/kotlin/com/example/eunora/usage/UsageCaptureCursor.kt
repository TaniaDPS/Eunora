package com.example.eunora.usage

const val USAGE_QUERY_MARGIN_MS = 2_000L
const val USAGE_POLL_MS = 15_000L
// Keep one aggregation window mutable. Publication time is not event time.
const val USAGE_REPLAY_MS = WINDOW_MS
const val USAGE_LOOKBACK_MS = 5 * 60_000L

/** Only the settled prefix reaches aggregation; overlapping SDK reads cannot double count. */
class UsageCaptureCursor(
    private val aggregation: UsageAggregation,
    private val noPreAuthorizationLookback: Boolean = false,
    private val read: (Long, Long) -> List<UsageSignal>?,
) {
    private val authorizedStart = aggregation.cursor
    private var lastReadAt: Long? = null
    private var lastEventCount = 0
    private var readFailed = false
    private var recoveredClosures = 0
    var observedThrough = aggregation.cursor
        private set

    fun collect(now: Long, workEnd: Long, synthetic: List<UsageSignal> = emptyList()): Boolean {
        val start = aggregation.cursor
        val end = minOf(now - USAGE_QUERY_MARGIN_MS, workEnd)
        if (end <= start) return true
        val events = try { read(maxOf(if (noPreAuthorizationLookback) authorizedStart else 0L, start - USAGE_LOOKBACK_MS), end) }
            catch (_: RuntimeException) { readFailed = true; return false }
        if (events == null) { readFailed = true; return false }
        readFailed = false
        lastReadAt = now
        lastEventCount = events.size
        val combined = (events + synthetic).distinct().sortedBy { it.at }
        if (start == authorizedStart) aggregation.restoreBeforeStart(combined.filter { it.at < start })
        recoveredClosures += aggregation.reconcileClosures(combined.filter { it.at < start })
        val settled = minOf(end, maxOf(start, now - USAGE_QUERY_MARGIN_MS - USAGE_REPLAY_MS))
        combined.filter { it.at >= start && it.at < settled }.forEach(aggregation::accept)
        aggregation.advance(settled)
        observedThrough = end
        return true
    }

    fun diagnostics(): Map<String, Any?> = mapOf(
        "last_read_success_ms" to lastReadAt,
        "last_read_event_count" to lastEventCount,
        "settled_through_ms" to aggregation.cursor,
        "read_failed" to readFailed,
        "late_closures_recovered" to recoveredClosures,
    ) + aggregation.diagnostics()

    /** Stop immediately. An unsettled tail is missing coverage, never inferred usage. */
    fun finish(at: Long) {
        if (at > aggregation.cursor) aggregation.advanceUnobserved(at)
        aggregation.flush()
    }
}
