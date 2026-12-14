"""Fixed-text paper-cut notifications."""

def popup_due(enabled, new_notes, last_ts, now):
    return enabled and new_notes > 0 and now - last_ts >= 3600
