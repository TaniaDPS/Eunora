package com.example.eunora.usage

import org.junit.Assert.*
import org.junit.Test

class UsageCaptureCursorTest {
    @Test fun expiryKeepsTheSettledObservedPrefixSeparateFromTheUnknownTail() {
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(0, "own", true, "focus", rows::add)
        val cursor = UsageCaptureCursor(aggregation) { start, _ ->
            if (start == 0L) listOf(signal(0, SignalKind.RESUME)) else emptyList()
        }
        cursor.collect(100_000, 200_000)
        cursor.finish(100_000)
        assertEquals(38_000L, rows.sumOf { it.categories["video"]?.milliseconds ?: 0L })
        assertEquals(62_000L, rows.sumOf { it.unobserved })
        assertEquals(0L, rows.first().unobserved)
        assertEquals(38_000L, rows.first().end)
        assertTrue(rows.drop(1).all { it.categories.isEmpty() })
        assertPartition(rows)
    }
    private val video = "com.google.android.youtube"
    private fun signal(at: Long, kind: SignalKind) = UsageSignal(at, kind, video, video)
    private fun assertPartition(rows: List<UsageWindow>) {
        rows.forEach { assertEquals(it.end - it.start, it.unobserved + it.idle + it.excluded + it.categories.values.sumOf { c -> c.milliseconds }) }
        rows.zipWithNext().forEach { (a, b) -> assertEquals(a.end, b.start) }
    }

    @Test fun eventPublishedBehindTheObservedCursorIsRequeriedAndCountedOnce() {
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(0, "own", false, "focus", rows::add)
        val requests = mutableListOf<Pair<Long, Long>>()
        val events = listOf(signal(5_000, SignalKind.RESUME), signal(20_000, SignalKind.PAUSE))
        val cursor = UsageCaptureCursor(aggregation) { start, end ->
            requests.add(start to end)
            if (requests.size == 1) emptyList() else (events + events).filter { it.at >= start && it.at < end }
        }
        assertTrue(cursor.collect(30_000, 200_000))
        assertEquals(28_000L, cursor.observedThrough)
        assertEquals(0L, aggregation.cursor)
        assertTrue(cursor.collect(45_000, 200_000)) // SDK now publishes events older than 28s.
        assertEquals(0L, requests[1].first)
        cursor.collect(90_000, 200_000)
        cursor.collect(125_000, 200_000)
        aggregation.flush()
        assertEquals(15_000L, rows.sumOf { it.categories["video"]?.milliseconds ?: 0 })
        assertEquals(1, rows.sumOf { it.categories["video"]?.openings ?: 0 })
        assertEquals(63_000L, rows.sumOf { it.end - it.start })
        assertPartition(rows)
    }

    @Test fun stoppingBeforeSettlementPreservesUnknownCoverageInsteadOfOwnAppAssumptions() {
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(0, "own", false, "focus", rows::add)
        aggregation.seedOwnActivity(true, false)
        val cursor = UsageCaptureCursor(aggregation) { _, _ -> listOf(signal(2_000, SignalKind.RESUME)) }
        cursor.collect(10_000, 100_000)
        cursor.finish(10_000)
        assertEquals(10_000L, rows.single().unobserved)
        assertEquals(0L, rows.single().excluded)
        assertTrue(rows.single().categories.isEmpty())
        assertPartition(rows)
    }

    @Test fun overlappingReadsPreserveScreenBoundariesWithoutDuplicateOpenings() {
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(0, "own", true, "focus", rows::add)
        val events = listOf(signal(5_000, SignalKind.RESUME), signal(15_000, SignalKind.SCREEN_OFF),
            signal(25_000, SignalKind.SCREEN_ON), signal(30_000, SignalKind.RESUME), signal(35_000, SignalKind.PAUSE))
        var published = false
        val cursor = UsageCaptureCursor(aggregation) { start, end ->
            if (!published) emptyList() else (events + events).filter { it.at >= start && it.at < end }
        }
        cursor.collect(30_000, 200_000)
        published = true
        cursor.collect(45_000, 200_000)
        cursor.collect(90_000, 200_000)
        cursor.collect(125_000, 200_000)
        aggregation.flush()
        assertEquals(15_000L, rows.sumOf { it.categories["video"]?.milliseconds ?: 0 })
        assertEquals(2, rows.sumOf { it.categories["video"]?.openings ?: 0 })
        assertEquals(10_000L, rows.sumOf { it.idle })
        assertPartition(rows)
    }

    @Test fun unavailableReadCannotAdvanceEitherCursor() {
        val aggregation = UsageAggregation(0, "own", false, "focus") {}
        val cursor = UsageCaptureCursor(aggregation) { _, _ -> null }
        assertFalse(cursor.collect(100_000, 200_000))
        assertEquals(0L, aggregation.cursor)
        assertEquals(0L, cursor.observedThrough)
    }
}
