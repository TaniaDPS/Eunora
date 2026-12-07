package com.example.eunora.usage

import org.junit.Assert.*
import org.junit.Test

class GeneralUsageCursorTest {
    @Test fun startsAtAuthorizationAndKeepsGeneralWindowsDisjoint() {
        val rows = mutableListOf<UsageWindow>()
        val start = 120_000L
        val a = UsageAggregation(start, "eunora", false, null, rows::add)
        a.seedOwnActivity(true, false, true)
        val reads = mutableListOf<Long>()
        val c = UsageCaptureCursor(a, true) { from, _ ->
            reads.add(from)
            listOf(UsageSignal(start + 1000, SignalKind.RESUME, "com.instagram.android", "ig"))
        }
        assertTrue(c.collect(start + 180_000, start + 200_000))
        c.finish(start + 180_000)
        assertTrue(reads.all { it >= start })
        assertTrue(rows.isNotEmpty())
        assertTrue(rows.all { it.focusId == null && it.start >= start })
        assertTrue(rows.zipWithNext().all { (a, b) -> a.end == b.start })
        assertTrue(rows.all { row -> row.categories.values.sumOf { it.milliseconds } + row.unobserved + row.idle + row.excluded == row.end - row.start })
    }
}
