package com.example.eunora.usage

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UsageNoticePublicationTest {
    @Test fun sameModeNeverRepostsEvenAfterDismissal() {
        val publication = UsageNoticePublication()
        assertTrue(publication.needsStandalone(true))
        publication.standalonePublished(true)
        // The decision does not consult the notification tray. Repeated consent
        // confirmations after a user dismisses the notice are no-ops.
        repeat(100) { assertFalse(publication.needsStandalone(true)) }
    }

    @Test fun modeChangePublishesExactlyOnce() {
        val publication = UsageNoticePublication()
        publication.standalonePublished(true)
        assertTrue(publication.needsStandalone(false))
        publication.standalonePublished(false)
        assertFalse(publication.needsStandalone(false))
        assertTrue(publication.needsStandalone(true))
        publication.standalonePublished(true)
        assertFalse(publication.needsStandalone(true))
    }

    @Test fun focusHandoverRestoresStandaloneOnlyOnce() {
        val publication = UsageNoticePublication()
        publication.standalonePublished(false)
        repeat(3) { publication.focusPublished() }
        assertTrue(publication.needsStandalone(false))
        publication.standalonePublished(false)
        repeat(3) { assertFalse(publication.needsStandalone(false)) }
    }

    @Test fun newServicePublishesAgain() {
        val previous = UsageNoticePublication()
        previous.standalonePublished(true)
        assertFalse(previous.needsStandalone(true))
        assertTrue(UsageNoticePublication().needsStandalone(true))
    }
}
