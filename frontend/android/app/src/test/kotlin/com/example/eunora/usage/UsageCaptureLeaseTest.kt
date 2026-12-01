package com.example.eunora.usage

import org.junit.Assert.*
import org.junit.Test

class UsageCaptureLeaseTest {
    @Test fun requestForConfirmationDoesNotExtendThe120SecondLease() {
        val lease = UsageCaptureLease()
        lease.confirm(0)
        assertEquals(120_000L, lease.remaining(0))
        assertFalse(lease.confirmationDue(59_999))
        assertTrue(lease.confirmationDue(60_000))
        assertFalse(lease.confirmationDue(60_001))
        assertFalse(lease.expired(119_999))
        assertTrue(lease.expired(120_000))
        assertEquals(0L, lease.remaining(180_000))
    }

    @Test fun confirmedBackgroundRenewalsSustainALongFocus() {
        val lease = UsageCaptureLease()
        lease.confirm(0)
        for (tick in 60_000L..600_000L step 60_000L) {
            assertTrue(lease.confirmationDue(tick))
            assertFalse(lease.expired(tick))
            lease.confirm(tick)
        }
        assertTrue(lease.expired(720_000))
    }

    @Test fun batterySuspensionWithoutConfirmationExpiresAndRevocationClearsAuthority() {
        val lease = UsageCaptureLease()
        lease.confirm(1_000)
        assertTrue(lease.expired(400_000))
        lease.confirm(400_000)
        assertFalse(lease.expired(400_001))
        lease.clear()
        assertTrue(lease.expired(400_001))
    }
}
