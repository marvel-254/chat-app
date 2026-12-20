// Stub for non-web platforms: no service-worker actions exist there, so this
// is a no-op. Kept so the conditional import resolves everywhere.

/// Registers the web listener that drains service-worker mark-read actions.
void registerWebNotificationActions() {}