Map<String, dynamic> profileDetailsUpdatePayload({
  required DateTime updatedAt,
  String? about,
  String? photoVisibility,
  String? statusVisibility,
  String? aboutVisibility,
  bool? readReceiptsEnabled,
  Duration? defaultMessageExpiry,
  Duration? autoLockTimer,
  String? gamePlatform,
  String? gameUsername,
  String? gameStatus,
  String? gameVisibility,
  bool clearDefaultMessageExpiry = false,
  bool clearAutoLockTimer = false,
}) {
  final updates = <String, dynamic>{
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  if (about != null) {
    updates['about'] = about.trim().isEmpty ? null : about.trim();
  }
  if (photoVisibility != null) updates['photo_visibility'] = photoVisibility;
  if (statusVisibility != null) updates['status_visibility'] = statusVisibility;
  if (aboutVisibility != null) updates['about_visibility'] = aboutVisibility;
  if (readReceiptsEnabled != null) {
    updates['read_receipts_enabled'] = readReceiptsEnabled;
  }
  // Explicit clear writes null; otherwise only set when a duration is provided
  // (so an omitted field never overwrites the stored default).
  if (clearDefaultMessageExpiry) {
    updates['default_message_expiry'] = null;
  } else if (defaultMessageExpiry != null) {
    updates['default_message_expiry'] = _intervalLiteral(defaultMessageExpiry);
  }
  if (clearAutoLockTimer) {
    updates['auto_lock_timer'] = null;
  } else if (autoLockTimer != null) {
    updates['auto_lock_timer'] = _intervalLiteral(autoLockTimer);
  }
  if (gamePlatform != null) updates['game_platform'] = gamePlatform;
  if (gameUsername != null) updates['game_username'] = gameUsername;
  if (gameStatus != null) updates['game_status'] = gameStatus;
  if (gameVisibility != null) updates['game_visibility'] = gameVisibility;

  return updates;
}

String _intervalLiteral(Duration value) => '${value.inSeconds} seconds';