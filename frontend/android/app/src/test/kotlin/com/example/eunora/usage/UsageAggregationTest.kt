package com.example.eunora.usage

import org.junit.Assert.*
import org.junit.Test

class UsageAggregationTest {
    @Test fun splitScreenOrBackgroundStartCannotAssumeExclusiveOwnActivity() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.seedOwnActivity(true, false, ownForeground = false)
        a.advance(10_000)
        a.accept(signal(10_000, SignalKind.RESUME, social))
        a.advance(70_000); a.flush()
        assertEquals(10_000L, rows.sumOf { it.unobserved })
        assertEquals(0L, rows.sumOf { it.excluded })
        assertEquals(60_000L, duration(rows, "social"))
        assertPartition(rows)
    }
    @Test fun verifiedLiteVariantsAreRecognizedWithoutMatchingLookalikePackages() {
        assertEquals("social", UsageCategories.category("com.instagram.lite"))
        for (app in listOf("com.zhiliaoapp.musically", "com.zhiliaoapp.musically.go", "com.tiktok.lite.go", "com.ss.android.ugc.tiktok.lite")) {
            assertEquals("video", UsageCategories.category(app))
        }
        assertEquals("unknown", UsageCategories.category("com.instagram.android.clone"))
        assertEquals("unknown", UsageCategories.category("com.tiktok.unverified"))
    }

    @Test fun missingOwnPauseNeverTurnsOverlappingAppsIntoObservedTime() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.seedOwnActivity(true, false)
        a.accept(signal(10_000, SignalKind.RESUME, social))
        a.advance(70_000); a.flush()
        assertEquals(10_000L, rows.sumOf { it.excluded })
        assertEquals(60_000L, rows.sumOf { it.unobserved })
        assertEquals(0L, duration(rows, "social"))
        assertPartition(rows)
    }
    @Test fun android10OwnSeedAndLauncherTransitionRetainCompleteObservedRun() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.seedOwnActivity(true, false)
        a.accept(signal(1_000, SignalKind.PAUSE, own))
        a.accept(signal(1_000, SignalKind.RESUME, "launcher"))
        a.accept(signal(2_000, SignalKind.PAUSE, "launcher"))
        a.accept(signal(2_000, SignalKind.RESUME, social))
        a.advance(362_000); a.flush()
        assertEquals(1_000L, rows.sumOf { it.excluded })
        assertEquals(0L, rows.sumOf { it.unobserved })
        assertEquals(360_000L, duration(rows, "social"))
        assertPartition(rows)
    }

    @Test fun ambiguityIsSplitFromTheSubsequentCompleteRun() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.accept(signal(0, SignalKind.RESUME, video))
        a.accept(signal(10_000, SignalKind.RESUME, social))
        a.accept(signal(20_000, SignalKind.PAUSE, video))
        a.advance(380_000); a.flush()
        assertEquals(10_000L, rows.sumOf { it.unobserved })
        assertTrue(rows.filter { it.start >= 20_000 }.all { it.unobserved == 0L })
        assertTrue(rows.any { it.start == 20_000L })
        assertEquals(360_000L, duration(rows, "social"))
        assertPartition(rows)
    }
    private val own = "com.example.eunora"
    private val video = "com.google.android.youtube"
    private val social = "com.instagram.android"
    private fun signal(time: Long, kind: SignalKind, app: String = video, instance: String = app) = UsageSignal(time, kind, app, instance)
    private fun duration(rows: List<UsageWindow>, category: String) = rows.sumOf { it.categories[category]?.milliseconds ?: 0 }
    private fun openings(rows: List<UsageWindow>, category: String) = rows.sumOf { it.categories[category]?.openings ?: 0 }
    private fun assertPartition(rows: List<UsageWindow>) {
        for (row in rows) assertEquals(row.end - row.start,
            row.unobserved + row.idle + row.excluded + row.categories.values.sumOf { it.milliseconds })
        rows.zipWithNext().forEach { (a, b) -> assertEquals(a.end, b.start) }
    }

    @Test fun knownUseIsCountedOnceAndUnobservedTimeIsNotZeroUse() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, false, "focus", rows::add)
        a.accept(signal(10_000, SignalKind.RESUME))
        a.accept(signal(10_000, SignalKind.RESUME))
        a.accept(signal(20_000, SignalKind.PAUSE))
        a.advance(60_000)
        assertEquals(10_000L, duration(rows, "video"))
        assertEquals(1, openings(rows, "video"))
        assertEquals(50_000L, rows.sumOf { it.unobserved })
        assertPartition(rows)
    }

    @Test fun minuteWindowsAreHalfOpenAndIndependentOfPollingFrequency() {
        fun run(ticks: Boolean): List<UsageWindow> {
            val rows = mutableListOf<UsageWindow>()
            val a = UsageAggregation(50_000, own, false, "focus", rows::add)
            a.accept(signal(50_000, SignalKind.RESUME))
            if (ticks) for (end in 51_000L..129_000L step 1_000) a.advance(end)
            a.advance(130_000)
            a.flush()
            return rows
        }
        val rows = run(false)
        assertEquals(rows, run(true))
        assertEquals(listOf(50_000L, 60_000L, 120_000L), rows.map { it.start })
        assertEquals(80_000L, duration(rows, "video"))
        assertEquals(1, openings(rows, "video"))
        assertPartition(rows)
    }

    @Test fun navigatingActivitiesInsideOneAppDoesNotInventOpenings() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.accept(signal(0, SignalKind.RESUME, video, "first"))
        a.accept(signal(10_000, SignalKind.PAUSE, video, "first"))
        a.accept(signal(10_000, SignalKind.RESUME, video, "second"))
        a.advance(30_000); a.flush()
        assertEquals(30_000L, duration(rows, "video"))
        assertEquals(1, openings(rows, "video"))
        assertPartition(rows)
    }

    @Test fun concurrentResumedAppsAreMissingCoverageNotDoubleCounted() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.accept(signal(0, SignalKind.RESUME, video))
        a.accept(signal(10_000, SignalKind.RESUME, social))
        a.accept(signal(30_000, SignalKind.PAUSE, video))
        a.advance(40_000); a.flush()
        assertEquals(10_000L, duration(rows, "video"))
        assertEquals(10_000L, duration(rows, "social"))
        assertEquals(20_000L, rows.sumOf { it.unobserved })
        assertPartition(rows)
    }

    @Test fun multipleInstancesOfOnePackageDoNotMultiplyDuration() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.accept(signal(0, SignalKind.RESUME, video, "first"))
        a.accept(signal(10_000, SignalKind.RESUME, video, "second"))
        a.accept(signal(20_000, SignalKind.PAUSE, video, "first"))
        a.advance(30_000); a.flush()
        assertEquals(30_000L, duration(rows, "video"))
        assertEquals(1, openings(rows, "video"))
        assertPartition(rows)
    }

    @Test fun oldAndroidPauseForPreviousAppDoesNotStopCurrentApp() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, false, "focus", rows::add)
        a.accept(signal(0, SignalKind.RESUME, video))
        a.accept(signal(10_000, SignalKind.RESUME, social))
        a.accept(signal(12_000, SignalKind.PAUSE, video))
        a.advance(30_000); a.flush()
        assertEquals(10_000L, duration(rows, "video"))
        assertEquals(20_000L, duration(rows, "social"))
        assertPartition(rows)
    }

    @Test fun screenOffAndLockNeverAccumulateForegroundUse() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.accept(signal(0, SignalKind.RESUME))
        a.accept(signal(10_000, SignalKind.SCREEN_OFF))
        a.accept(signal(20_000, SignalKind.SCREEN_ON))
        a.accept(signal(20_000, SignalKind.LOCK))
        a.accept(signal(30_000, SignalKind.UNLOCK))
        a.accept(signal(35_000, SignalKind.RESUME))
        a.accept(signal(36_000, SignalKind.UNLOCK)) // duplicate broadcast must not clear the activity
        a.advance(40_000); a.flush()
        assertEquals(15_000L, duration(rows, "video"))
        assertEquals(20_000L, rows.sumOf { it.idle })
        assertEquals(5_000L, rows.sumOf { it.unobserved })
        assertEquals(2, openings(rows, "video"))
        assertPartition(rows)
    }

    @Test fun ownAppIsExcludedAndUnlistedAppsRemainUnknown() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, false, "focus", rows::add)
        a.seedOwnActivity(true, false)
        a.accept(signal(10_000, SignalKind.RESUME, "com.android.chrome"))
        a.advance(30_000); a.flush()
        assertEquals(10_000L, rows.sumOf { it.excluded })
        assertEquals(20_000L, duration(rows, "unknown"))
        assertEquals("unknown", UsageCategories.category("org.example.editor"))
        assertPartition(rows)
    }

    @Test fun resumeBehindTheLockScreenDoesNotBecomeObservedUse() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.accept(signal(0, SignalKind.SCREEN_OFF))
        a.accept(signal(1_000, SignalKind.RESUME))
        a.accept(signal(10_000, SignalKind.SCREEN_ON))
        a.accept(signal(10_000, SignalKind.LOCK))
        a.accept(signal(12_000, SignalKind.RESUME))
        a.advance(20_000); a.flush()
        assertEquals(0L, duration(rows, "video"))
        assertEquals(20_000L, rows.sumOf { it.idle })
    }

    @Test fun processRestartAndBootDoNotCarryAnUnobservedForegroundApp() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.seedOwnActivity(true, false, ownForeground = false)
        a.advance(10_000)
        a.accept(signal(10_000, SignalKind.RESUME))
        a.accept(signal(20_000, SignalKind.SHUTDOWN))
        a.accept(signal(25_000, SignalKind.STARTUP))
        a.advance(30_000); a.flush()
        assertEquals(20_000L, rows.sumOf { it.unobserved })
        assertEquals(10_000L, duration(rows, "video"))
        assertPartition(rows)
    }

    @Test fun separateCaptureSegmentsKeepTheirOwnContextAndDoNotOverlap() {
        val rows = mutableListOf<UsageWindow>()
        val first = UsageAggregation(0, own, false, "first", rows::add)
        first.accept(signal(0, SignalKind.RESUME)); first.advance(10_000); first.flush()
        val resumed = UsageAggregation(20_000, own, false, "second", rows::add)
        resumed.advance(30_000); resumed.flush()
        assertEquals(listOf("first", "second"), rows.map { it.focusId })
        assertEquals(10_000L, duration(rows, "video"))
        assertEquals(10_000L, rows.last().unobserved)
    }

    @Test fun wallClockChangesAndRebootAreDifferentFromNormalElapsedTime() {
        assertFalse(clockDiscontinuous(60_000, 60_000))
        assertTrue(clockDiscontinuous(-60_000, 60_000))
        assertTrue(clockDiscontinuous(120_000, 60_000))
        assertTrue(clockDiscontinuous(10_000, -1))
    }

    @Test fun unmatchedEventsAfterShutdownAreExcludedUntilStartup() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, true, "focus", rows::add)
        a.accept(signal(0, SignalKind.RESUME, video))
        a.accept(signal(10_000, SignalKind.SHUTDOWN))
        a.accept(signal(12_000, SignalKind.RESUME, social))
        a.accept(signal(20_000, SignalKind.STARTUP))
        a.accept(signal(25_000, SignalKind.RESUME, social))
        a.advance(30_000); a.flush()
        assertEquals(10_000L, duration(rows, "video"))
        assertEquals(5_000L, duration(rows, "social"))
        assertEquals(15_000L, rows.sumOf { it.unobserved })
        assertPartition(rows)
    }

    @Test fun backgroundConsentRenewalDoesNotAssumeOwnAppForeground() {
        val rows = mutableListOf<UsageWindow>()
        val a = UsageAggregation(0, own, false, "focus", rows::add)
        a.seedOwnActivity(true, false, ownForeground = false)
        a.advance(10_000); a.flush()
        assertEquals(0L, rows.sumOf { it.excluded })
        assertEquals(10_000L, rows.sumOf { it.unobserved })
        assertPartition(rows)
    }
}
