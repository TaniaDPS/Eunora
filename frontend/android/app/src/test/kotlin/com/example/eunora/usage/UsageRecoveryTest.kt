package com.example.eunora.usage

import org.junit.Assert.*
import org.junit.Test

class UsageRecoveryTest {
    @Test fun latePreAuthorizationPauseRetiresRestoredCandidateWithoutRewritingPublishedWindows() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(300_000, "own", true, "focus", rows::add)
        a.seedOwnActivity(true, false, ownForeground = false)
        var reads = 0
        val cursor = UsageCaptureCursor(a) { from, to ->
            reads++
            listOfNotNull(
                UsageSignal(290_000, SignalKind.RESUME, "com.instagram.android", "ig"),
                if (reads > 1) UsageSignal(295_000, SignalKind.PAUSE, "com.instagram.android", "ig") else null,
            ).filter { it.at >= from && it.at < to }
        }
        cursor.collect(422_000, 600_000)
        val published = rows.map { it.copy(categories = it.categories.mapValues { (_, usage) -> usage.copy() }) }
        assertEquals(60_000L, published.sumOf { it.end - it.start })
        cursor.collect(452_000, 600_000); a.flush()
        assertEquals(published, rows.take(published.size))
        assertEquals(1, cursor.diagnostics()["late_closures_recovered"])
        assertEquals(30_000L, rows.sumOf { it.unobserved })
        assertEquals(60_000L, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
        assertEquals(0, rows.sumOf { it.categories["social"]?.openings ?: 0 })
        assertTrue(rows.all { it.start >= 300_000 && it.focusId == "focus" })
        assertPartition(rows, 90_000)
    }

    @Test fun lateHistoricalPauseClosesOnlyItsActivityAndPreservesOtherAmbiguousCandidates() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(300_000, "own", true, "focus", rows::add)
        a.seedOwnActivity(true, false, ownForeground = false)
        var reads = 0
        val cursor = UsageCaptureCursor(a) { from, to ->
            reads++
            listOfNotNull(
                UsageSignal(289_000, SignalKind.RESUME, "com.google.android.youtube", "yt"),
                UsageSignal(290_000, SignalKind.RESUME, "com.instagram.android", "ig-first"),
                UsageSignal(291_000, SignalKind.RESUME, "com.instagram.android", "ig-second"),
                if (reads > 1) UsageSignal(295_000, SignalKind.PAUSE, "com.instagram.android", "ig-first") else null,
            ).filter { it.at >= from && it.at < to }
        }
        cursor.collect(422_000, 600_000)
        val published = rows.toList()
        cursor.collect(452_000, 600_000); a.flush()
        assertEquals(published, rows.take(published.size))
        assertEquals(1, cursor.diagnostics()["late_closures_recovered"])
        assertEquals(2, cursor.diagnostics()["active_candidate_count"])
        assertEquals("ambiguous", cursor.diagnostics()["reconstruction_state"])
        assertTrue(rows.all { it.categories.isEmpty() && it.start >= 300_000 })
        assertEquals(90_000L, rows.sumOf { it.unobserved })
        assertPartition(rows, 90_000)
    }

    @Test fun lateHistoricalPauseCannotRemoveNewerOrEqualTimestampResumes() {
        for (resumedAt in listOf(295_000L, 310_000L)) {
            val rows = mutableListOf<UsageWindow>()
            val a = UsageAggregation(300_000, "own", true, "focus", rows::add)
            a.seedOwnActivity(true, false, ownForeground = false)
            var reads = 0
            val cursor = UsageCaptureCursor(a) { from, to ->
                reads++
                listOfNotNull(
                    UsageSignal(290_000, SignalKind.RESUME, "com.instagram.android", "ig"),
                    UsageSignal(resumedAt, SignalKind.RESUME, "com.instagram.android", "ig"),
                    if (reads > 1) UsageSignal(295_000, SignalKind.PAUSE, "com.instagram.android", "ig") else null,
                ).filter { it.at >= from && it.at < to }
            }
            cursor.collect(422_000, 600_000)
            val published = rows.map { it.copy(categories = it.categories.mapValues { (_, usage) -> usage.copy() }) }
            cursor.collect(452_000, 600_000); a.flush()
            assertEquals(published, rows.take(published.size))
            assertEquals(0, cursor.diagnostics()["late_closures_recovered"])
            assertEquals(90_000L, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
            assertEquals(0, rows.sumOf { it.categories["social"]?.openings ?: 0 })
            assertTrue(rows.all { it.start >= 300_000 })
            assertPartition(rows, 90_000)
        }
    }
    @Test fun historyDoesNotHideANewOpeningAfterAuthorization() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(300_000, "own", true, "focus", rows::add)
        a.seedOwnActivity(true, false, ownForeground = false)
        val cursor = UsageCaptureCursor(a) { _, _ -> listOf(
            UsageSignal(290_000, SignalKind.RESUME, "com.instagram.android", "ig"),
            UsageSignal(295_000, SignalKind.PAUSE, "com.instagram.android", "ig"),
            UsageSignal(310_000, SignalKind.RESUME, "com.instagram.android", "ig"),
        ) }
        cursor.collect(400_000, 600_000); a.flush()
        assertEquals(1, rows.sumOf { it.categories["social"]?.openings ?: 0 })
        assertEquals(28_000L, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
        assertEquals(10_000L, rows.sumOf { it.unobserved })
        assertPartition(rows, 38_000)
    }
    @Test fun currentLockAndScreenStateOverrideHistoricalResumesWithoutInventingUsage() {
        for (locked in listOf(false, true)) {
            val rows = mutableListOf<UsageWindow>()
            val a = UsageAggregation(300_000, "own", true, "focus", rows::add)
            a.seedOwnActivity(!locked, locked, ownForeground = false)
            val cursor = UsageCaptureCursor(a) { _, _ -> listOf(
                UsageSignal(280_000, SignalKind.SCREEN_OFF),
                UsageSignal(290_000, SignalKind.SCREEN_ON),
                UsageSignal(295_000, SignalKind.UNLOCK),
                UsageSignal(296_000, SignalKind.RESUME, "com.instagram.android", "ig"),
            ) }
            cursor.collect(400_000, 600_000); a.flush()
            assertEquals(if (locked) 38_000L else 0L, rows.sumOf { it.idle })
            assertEquals(if (locked) 0L else 38_000L, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
            assertTrue(rows.all { it.start >= 300_000 })
        }
    }
    @Test fun normalTransitionsAreConservedAcrossSupportedEventSemantics() {
        for (api in listOf(24, 28, 29, 32, 33, 36)) {
            val rows = mutableListOf<UsageWindow>()
            val a = UsageAggregation(0, "own", api >= 29, "focus", rows::add)
            a.seedOwnActivity(true, false)
            a.accept(UsageSignal(0, SignalKind.RESUME, "own", "own:Main"))
            a.accept(UsageSignal(1_000, SignalKind.PAUSE, "own", "own:Main"))
            a.accept(UsageSignal(1_000, SignalKind.RESUME, "launcher", "launcher:Main"))
            a.accept(UsageSignal(2_000, SignalKind.PAUSE, "launcher", "launcher:Main"))
            val apps = listOf("com.instagram.android", "com.whatsapp", "com.zhiliaoapp.musically", "com.google.android.youtube")
            for ((index, app) in apps.withIndex()) {
                val start = 2_000L + index * 2_000
                a.accept(UsageSignal(start, SignalKind.RESUME, app, "$app:Main"))
                a.accept(UsageSignal(start + 2_000, SignalKind.PAUSE, app, "$app:Main"))
            }
            a.flush()
            assertEquals("API $api", 1_000L, rows.sumOf { it.excluded })
            assertEquals(1_000L, rows.sumOf { it.categories["unknown"]?.milliseconds ?: 0 })
            assertEquals(2_000L, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
            assertEquals(2_000L, rows.sumOf { it.categories["communication"]?.milliseconds ?: 0 })
            assertEquals(4_000L, rows.sumOf { it.categories["video"]?.milliseconds ?: 0 })
            assertEquals(0L, rows.sumOf { it.unobserved })
            assertPartition(rows, 10_000)
        }
    }

    @Test fun ownLifecycleAnchorAndPauseReleaseOrphansWithoutGuessingExternalWindowMode() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, "own", true, "focus", rows::add)
        a.accept(UsageSignal(0, SignalKind.RESUME, "com.instagram.android", "ig"))
        a.accept(UsageSignal(10_000, SignalKind.RESUME, "com.whatsapp", "wa"))
        a.accept(UsageSignal(40_000, SignalKind.OWN_FULLSCREEN, "own", "own:Main"))
        a.accept(UsageSignal(45_000, SignalKind.PAUSE, "own", "own:Main"))
        a.accept(UsageSignal(45_000, SignalKind.RESUME, "com.google.android.youtube", "yt"))
        a.advance(65_000); a.flush()
        assertEquals(30_000L, rows.sumOf { it.unobserved })
        assertEquals(5_000L, rows.sumOf { it.excluded })
        assertEquals(20_000L, rows.sumOf { it.categories["video"]?.milliseconds ?: 0 })
        assertPartition(rows, 65_000)
    }

    @Test fun ambiguousHistoryDoesNotBecomeTheMostRecentExternalApp() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(300_000, "own", true, "focus", rows::add)
        a.seedOwnActivity(true, false, ownForeground = false)
        val cursor = UsageCaptureCursor(a) { _, _ -> listOf(
            UsageSignal(290_000, SignalKind.RESUME, "com.instagram.android", "ig"),
            UsageSignal(291_000, SignalKind.RESUME, "com.whatsapp", "wa"),
        ) }
        cursor.collect(400_000, 600_000); a.flush()
        assertEquals(38_000L, rows.sumOf { it.unobserved })
        assertTrue(rows.all { it.categories.isEmpty() })
        assertEquals("ambiguous", cursor.diagnostics()["reconstruction_state"])
        assertEquals(300_000L, cursor.diagnostics()["ambiguity_since_ms"])
        assertFalse(cursor.diagnostics().toString().contains("com.instagram"))
    }

    @Test fun oldClosureCannotRemoveANewerOrSameTimestampResume() {
        for (resumed in listOf(10_000L, 20_000L)) {
            val rows = mutableListOf<UsageWindow>()
            val a = UsageAggregation(0, "own", true, "focus", rows::add)
            a.accept(UsageSignal(0, SignalKind.RESUME, "com.instagram.android", "ig"))
            a.accept(UsageSignal(10_000, SignalKind.PAUSE, "com.instagram.android", "ig"))
            a.accept(UsageSignal(resumed, SignalKind.RESUME, "com.instagram.android", "ig"))
            a.advance(30_000)
            assertEquals(0, a.reconcileClosures(listOf(UsageSignal(10_000, SignalKind.PAUSE, "com.instagram.android", "ig"))))
            a.advance(40_000); a.flush()
            assertEquals(50_000L - resumed, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
            assertPartition(rows, 40_000)
        }
    }

    @Test fun emptyAndFailedReadsRemainDistinctAndHistoryIsBounded() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(900_000, "own", true, "focus", rows::add)
        var reads = 0
        val cursor = UsageCaptureCursor(a) { from, to ->
            assertTrue(from >= 600_000)
            assertTrue(to - from <= USAGE_LOOKBACK_MS + USAGE_REPLAY_MS + 40_000)
            if (++reads > 1) throw IllegalStateException("temporary reader failure")
            emptyList()
        }
        assertTrue(cursor.collect(1_000_000, 1_200_000))
        assertEquals(0, cursor.diagnostics()["last_read_event_count"])
        assertEquals(1_000_000L, cursor.diagnostics()["last_read_success_ms"])
        assertFalse(cursor.diagnostics()["read_failed"] as Boolean)
        assertFalse(cursor.collect(1_030_000, 1_200_000))
        assertEquals(938_000L, a.cursor)
        assertTrue(cursor.diagnostics()["read_failed"] as Boolean)
        cursor.finish(1_030_000)
        assertEquals(130_000L, rows.sumOf { it.unobserved })
        assertTrue(rows.all { it.categories.isEmpty() })
    }

    @Test fun restartUsesOnlyRecentStateAndLeavesAnUnobservedGapUntouched() {
        val rows = mutableListOf<UsageWindow>()
        val first = UsageAggregation(0, "own", true, "first", rows::add)
        first.accept(UsageSignal(0, SignalKind.RESUME, "com.instagram.android", "ig"))
        first.advance(30_000); first.flush()
        val restarted = UsageAggregation(90_000, "own", true, "second", rows::add)
        restarted.seedOwnActivity(true, false, ownForeground = false)
        val cursor = UsageCaptureCursor(restarted) { _, _ -> listOf(
            UsageSignal(80_000, SignalKind.RESUME, "com.google.android.youtube", "yt"),
        ) }
        cursor.collect(190_000, 300_000); restarted.flush()
        assertTrue(rows.none { it.start < 90_000 && it.end > 30_000 })
        assertEquals(30_000L, rows.filter { it.focusId == "first" }.sumOf { it.end - it.start })
        assertEquals(38_000L, rows.filter { it.focusId == "second" }.sumOf { it.categories["video"]?.milliseconds ?: 0 })
    }

    private fun assertPartition(rows: List<UsageWindow>, duration: Long) {
        assertEquals(duration, rows.sumOf { it.end - it.start })
        rows.forEach { assertEquals(it.end - it.start,
            it.unobserved + it.idle + it.excluded + it.categories.values.sumOf { c -> c.milliseconds }) }
        rows.zipWithNext().forEach { (a, b) -> assertEquals(a.end, b.start) }
    }
    @Test fun trustedOwnFullscreenAnchorClearsOldCandidatesWithoutSelectingAnExternalResume() {
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(0, "own", true, "focus", rows::add)
        aggregation.accept(UsageSignal(0, SignalKind.RESUME, "com.instagram.android", "instagram"))
        aggregation.seedOwnActivity(true, false, ownForeground = true)
        aggregation.advance(10_000); aggregation.flush()
        assertEquals(10_000L, rows.sumOf { it.excluded })
        assertEquals(0L, rows.sumOf { it.unobserved })
    }

    @Test fun boundedHistoryRestoresExternalStateButNeverCountsBeforeAuthorization() {
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(300_000, "own", true, "focus", rows::add)
        aggregation.seedOwnActivity(true, false, ownForeground = false)
        val cursor = UsageCaptureCursor(aggregation) { from, to ->
            listOf(UsageSignal(290_000, SignalKind.RESUME, "com.instagram.android", "instagram"))
                .filter { it.at >= from && it.at < to }
        }
        assertTrue(cursor.collect(400_000, 600_000))
        aggregation.flush()
        assertEquals(38_000L, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
        assertTrue(rows.all { it.start >= 300_000 })
        assertEquals(0, rows.sumOf { it.categories["social"]?.openings ?: 0 })
    }

    @Test fun lateExplicitClosureResolvesAmbiguityOnlyFromTheCurrentCursor() {
        val rows = mutableListOf<UsageWindow>()
        val aggregation = UsageAggregation(0, "own", true, "focus", rows::add)
        var reads = 0
        val cursor = UsageCaptureCursor(aggregation) { from, to ->
            reads++
            listOfNotNull(
                UsageSignal(0, SignalKind.RESUME, "com.google.android.youtube", "video"),
                UsageSignal(10_000, SignalKind.RESUME, "com.instagram.android", "social"),
                if (reads > 1) UsageSignal(15_000, SignalKind.PAUSE, "com.google.android.youtube", "video") else null,
            ).filter { it.at >= from && it.at < to }
        }
        cursor.collect(100_000, 600_000)
        cursor.collect(130_000, 600_000)
        aggregation.flush()
        assertEquals(28_000L, rows.filter { it.end <= 38_000 }.sumOf { it.unobserved })
        assertEquals(30_000L, rows.sumOf { it.categories["social"]?.milliseconds ?: 0 })
        assertEquals(68_000L, rows.sumOf { it.end - it.start })
    }
}
