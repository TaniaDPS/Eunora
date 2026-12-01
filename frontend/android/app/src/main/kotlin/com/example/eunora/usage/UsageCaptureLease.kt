package com.example.eunora.usage

/** A callback requests fresh authority; only confirmed configure() renews it. */
class UsageCaptureLease {
    private var expires = 0L
    private var nextConfirmation = 0L

    fun confirm(elapsed: Long) {
        expires = elapsed + 120_000L
        nextConfirmation = elapsed + 60_000L
    }

    fun clear() { expires = 0L }
    fun expired(elapsed: Long): Boolean = elapsed >= expires
    fun remaining(elapsed: Long): Long = maxOf(0, expires - elapsed)

    fun confirmationDue(elapsed: Long): Boolean {
        if (elapsed < nextConfirmation) return false
        nextConfirmation = elapsed + 60_000L
        return true
    }
}
