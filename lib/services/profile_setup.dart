import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/avatar_config.dart';
import '../models/profile.dart';
import '../screens/auth/auth_validation.dart';
import 'supabase.dart';

/// Whether the authenticated user still needs to finish profile setup.
///
/// Null means that the status has not been loaded yet. A failed/missing auth
/// session is handled by the auth gate rather than treated as completed.
final ValueNotifier<bool?> profileSetupRequired = ValueNotifier<bool?>(null);

/// Bounds profile lookups so a slow or stalled backend cannot pin the app on
/// its loading surface. The startup gate has a slightly longer outer bound.
const Duration profileSetupRequestTimeout = Duration(seconds: 8);

Future<bool>? _profileSetupRefresh;
String? _profileSetupRefreshUserId;
String? _profileSetupStatusUserId;
int _profileSetupRevision = 0;

/// Returns the current user id without making widget tests require Supabase to
/// have been initialized.
String? currentAuthenticatedUserId() {
  try {
    return Supa.currentUser?.id;
  } catch (_) {
    return null;
  }
}

/// A profile is complete when it has a usable username and either an uploaded
/// photo or an enabled Digital Avatar. The check is deliberately based on
/// server-backed profile data, never the local pre-auth onboarding flag.
bool profileNeedsSetup(Profile? profile, AvatarConfig? digitalConfig) {
  if (profile == null) return true;
  if (validateUsername(profile.username) != null) return true;
  final hasPhoto = profile.avatarUrl?.trim().isNotEmpty ?? false;
  return !hasPhoto && digitalConfig?.enabled != true;
}

/// Refresh the setup state from the persisted profile and avatar configuration.
///
/// A loaded status for the current account is reused, and simultaneous callers
/// share one request. Pass [force] after a profile write or when retrying a
/// failed request. Loading failures fail closed: the user is sent to setup,
/// where the screen can show a retryable error, rather than being allowed into
/// the app. A superseded caller follows the newest refresh instead of returning
/// a stale failure.
Future<bool> refreshProfileSetupStatus({bool force = false}) =>
    _refreshProfileSetupStatusWith(
      force: force,
      currentUserId: currentAuthenticatedUserId,
      fetchStatus: _fetchProfileSetupStatus,
    );

/// Test seam for the refresh coordinator. Production callers must use
/// [refreshProfileSetupStatus] so authentication always comes from Supa.
@visibleForTesting
Future<bool> refreshProfileSetupStatusForTests({
  required String? Function() currentUserId,
  required Future<bool> Function(String uid) fetchStatus,
  bool force = false,
}) =>
    _refreshProfileSetupStatusWith(
      force: force,
      currentUserId: currentUserId,
      fetchStatus: fetchStatus,
    );

Future<bool> _refreshProfileSetupStatusWith({
  required bool force,
  required String? Function() currentUserId,
  required Future<bool> Function(String uid) fetchStatus,
}) {
  final uid = currentUserId();
  final pending = _profileSetupRefresh;

  if (!force && pending == null && uid != null &&
      _profileSetupStatusUserId == uid) {
    final cached = profileSetupRequired.value;
    if (cached != null) return Future<bool>.value(cached);
  }
  if (!force && pending != null && _profileSetupRefreshUserId == uid) {
    return pending;
  }

  // Invalidating the revision prevents an older request from writing over a
  // forced refresh, a retry, or a different account's state.
  final revision = ++_profileSetupRevision;
  final request = _refreshProfileSetupStatus(
    uid,
    revision,
    currentUserId: currentUserId,
    fetchStatus: fetchStatus,
  );
  _profileSetupRefresh = request;
  _profileSetupRefreshUserId = uid;
  unawaited(request.then<void>(
    (_) => _clearProfileSetupRefresh(request),
    onError: (_, __) => _clearProfileSetupRefresh(request),
  ));
  return request;
}

void _clearProfileSetupRefresh(Future<bool> request) {
  if (identical(_profileSetupRefresh, request)) {
    _profileSetupRefresh = null;
    _profileSetupRefreshUserId = null;
  }
}

Future<bool> _refreshProfileSetupStatus(
  String? uid,
  int revision, {
  required String? Function() currentUserId,
  required Future<bool> Function(String uid) fetchStatus,
}) async {
  if (uid == null) {
    if (revision == _profileSetupRevision) {
      _profileSetupStatusUserId = null;
      profileSetupRequired.value = null;
    }
    return false;
  }

  try {
    // Keep the fetch separate from notifier writes. If the timeout wins, a
    // late response cannot overwrite the fail-closed state or a newer retry.
    final required = await fetchStatus(uid).timeout(
      profileSetupRequestTimeout,
    );
    if (!_isCurrentProfileRequest(uid, revision, currentUserId)) {
      // A forced refresh, retry, or account change has superseded this read.
      // Follow the newest result instead of reporting a stale failure to the
      // caller awaiting this future.
      return await _refreshProfileSetupStatusWith(
        force: false,
        currentUserId: currentUserId,
        fetchStatus: fetchStatus,
      );
    }
    _profileSetupStatusUserId = uid;
    profileSetupRequired.value = required;
    return required;
  } on TimeoutException {
    if (!_isCurrentProfileRequest(uid, revision, currentUserId)) {
      return await _refreshProfileSetupStatusWith(
        force: false,
        currentUserId: currentUserId,
        fetchStatus: fetchStatus,
      );
    }
    _profileSetupStatusUserId = uid;
    profileSetupRequired.value = true;
    return true;
  } catch (_) {
    if (!_isCurrentProfileRequest(uid, revision, currentUserId)) {
      return await _refreshProfileSetupStatusWith(
        force: false,
        currentUserId: currentUserId,
        fetchStatus: fetchStatus,
      );
    }
    _profileSetupStatusUserId = uid;
    profileSetupRequired.value = true;
    return true;
  }
}

bool _isCurrentProfileRequest(
  String uid,
  int revision,
  String? Function() currentUserId,
) =>
    revision == _profileSetupRevision && currentUserId() == uid;

Future<bool> _fetchProfileSetupStatus(String uid) async {
  final profile = await Supa.getProfile(uid);
  if (profile == null) return true;
  final hasPhoto = profile.avatarUrl?.trim().isNotEmpty ?? false;
  // A persisted photo is sufficient on its own. Avoid making an unrelated
  // Digital Avatar RPC a hard dependency for established photo accounts.
  final digitalConfig = hasPhoto
      ? profile.avatarConfig
      : await Supa.getDigitalAvatarConfig(uid);
  return profileNeedsSetup(profile, digitalConfig);
}

/// Verify that the server now contains a complete profile after setup saves.
Future<void> ensureProfileSetupComplete() async {
  final uid = currentAuthenticatedUserId();
  if (uid == null) {
    throw StateError('Sign in again to finish setting up your profile.');
  }
  // A cached status or an older in-flight read may predate the save.
  final required = await refreshProfileSetupStatus(force: true);
  if (currentAuthenticatedUserId() != uid) {
    throw StateError('Sign in again to finish setting up your profile.');
  }
  if (required) {
    throw StateError(
      'Your profile was saved, but setup could not be confirmed. Please try again.',
    );
  }
}

/// Resolve the destination after an authentication event.
///
/// Callers without a Supa session retain their existing destination. This also
/// keeps isolated widget tests independent of a live Supabase session.
Future<String> postAuthDestination(String fallback) async {
  final uid = currentAuthenticatedUserId();
  if (uid == null) return fallback;
  // Authentication challenges always take precedence over profile onboarding.
  if (Supa.passwordRecoveryPending.value) return '/reset-password';
  if (Supa.needsMfaChallenge()) return '/mfa-challenge';
  final required = await refreshProfileSetupStatus();
  // Do not let a read for an old auth event choose a destination after the
  // session has changed. The new auth event will resolve its own destination.
  if (currentAuthenticatedUserId() != uid) return fallback;
  return required ? '/profile-setup' : fallback;
}

/// Update the status after a screen-level profile read for [uid].
///
/// A screen read can invalidate older requests and update the shared gate only
/// while [uid] is still authenticated. This prevents an injected or stale
/// screen user from writing another account's router state.
void setProfileSetupStatus(String uid, bool? required) {
  if (currentAuthenticatedUserId() != uid) return;
  _profileSetupRevision += 1;
  _profileSetupRefresh = null;
  _profileSetupRefreshUserId = null;
  _profileSetupStatusUserId = uid;
  profileSetupRequired.value = required;
}

/// Reset the in-memory gate, primarily for account changes.
void resetProfileSetupStatus() {
  _profileSetupRevision += 1;
  _profileSetupRefresh = null;
  _profileSetupRefreshUserId = null;
  _profileSetupStatusUserId = null;
  profileSetupRequired.value = null;
}

/// Clear the gate for isolated tests.
void resetProfileSetupStatusForTests() => resetProfileSetupStatus();
