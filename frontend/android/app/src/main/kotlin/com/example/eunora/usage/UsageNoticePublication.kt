package com.example.eunora.usage

/** Publication state for one foreground capture service, confined to the main thread.
 * A user's dismissal does not change the published mode. Only a real mode change,
 * a handover from the shared focus notice, or a new service can publish again.
 */
internal class UsageNoticePublication {
    private var standaloneMode: Boolean? = null

    fun needsStandalone(general: Boolean): Boolean = standaloneMode != general

    fun standalonePublished(general: Boolean) {
        standaloneMode = general
    }

    fun focusPublished() {
        standaloneMode = null
    }
}
