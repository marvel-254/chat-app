import 'package:flutter/foundation.dart';
import 'package:bro_chat/services/keyed_stream_cache.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'dart:async';
import 'dart:developer' as dev;
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import '../models/profile.dart';
import '../models/profile_details_update.dart';
import '../models/profile_theme.dart';
import 'avatar_upload.dart';
import 'status_media_meta.dart';
import 'chat_mime_type.dart';
import '../models/avatar_config.dart';
import 'search_safety.dart';
import 'conversation_realtime.dart';
import 'reactions.dart' as reactions;
import 'message_safety.dart' as message_safety;
import 'read_receipts.dart' as read_receipts;
import 'block_report.dart' as block_report;
import 'social_connections.dart';
import 'legacy_message_codec.dart';
import 'local_cache.dart';
import 'cached_read_fallback.dart';

/// Represents the result of an operation that can succeed with a value or fail with an error.
sealed class Result<T> {
  const Result();

  /// Returns the value if successful, throws the wrapped error if failed.
  T get value => switch (this) {
        Ok(value: final v) => v,
        Err(error: final e) => throw e,
      };

  /// Returns the error if failed, or null if successful.
  Object? get error => switch (this) {
        Ok() => null,
        Err(error: final e) => e,
      };

  /// Returns the value if successful, or null if failed.
  T? get valueOrNull => switch (this) {
        Ok(value: final v) => v,
        Err() => null,
      };

  /// Whether this result succeeded with a value.
  bool get isOk => this is Ok<T>;

  /// Whether this result failed with an error.
  bool get isErr => this is Err<T>;
}

/// A successful result wrapping a value.
class Ok<T> extends Result<T> {
  const Ok(this.value);
  @override
  final T value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Ok<T> && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'Ok($value)';
}

/// A failed result wrapping an error.
class Err<T> extends Result<T> {
  const Err(this.error);
  @override
  final Object error;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Err<T> && other.error == error;

  @override
  int get hashCode => error.hashCode;

  @override
  String toString() => 'Err($error)';
}

class Supa {
  static SupabaseClient get client => Supabase.instance.client;
  static const _cloudStorageUrl = String.fromEnvironment(
    'CLOUD_STORAGE_URL',
  );

  static Map<String, String> get _storageHeaders {
    final session = client.auth.currentSession;
    if (session == null) {
      throw StateError('Sign in again to upload files.');
    }
    return {'Authorization': 'Bearer ${session.accessToken}'};
  }

  static Future<Map<String, dynamic>> _storagePost(String path,
      {Map<String, String>? query,
      List<int>? bytes,
      String? contentType,
      Map<String, dynamic>? jsonBody}) async {
    final uri =
        Uri.parse('$_cloudStorageUrl$path').replace(queryParameters: query);
    final response = await http.post(uri,
        headers: {
          ..._storageHeaders,
          if (contentType != null) 'Content-Type': contentType,
          if (jsonBody != null) 'Content-Type': 'application/json',
        },
        body: bytes ?? (jsonBody == null ? null : jsonEncode(jsonBody)));
    var body = <String, dynamic>{};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(body['error'] as String? ??
          "We couldn't upload that file. Please try again.");
    }
    return body;
  }

  // Auth
  static const String _configuredResetRedirectUrl = String.fromEnvironment(
    'PASSWORD_RESET_REDIRECT_URL',
  );

  /// Whether the current session arrived via a password-recovery link and
  /// has not yet completed the `/reset-password` step.
  static final ValueNotifier<bool> passwordRecoveryPending =
      ValueNotifier<bool>(false);

  /// Explicit redirect URL for password recovery emails.
  static String passwordResetRedirectUrl() {
    if (_configuredResetRedirectUrl.isNotEmpty) {
      return _configuredResetRedirectUrl;
    }
    if (kIsWeb) {
      return '${Uri.base.origin}/app/#/reset-password';
    }
    return 'io.bro.chat://reset-password';
  }

  /// Explicit redirect URL for OAuth sign-in callbacks.
  static String oauthRedirectUrl() {
    if (kIsWeb) {
      return '${Uri.base.origin}/app/';
    }
    return 'io.bro.chat://login-callback';
  }

  static Future<AuthResponse> signUp(
    String email,
    String password,
    String username,
  ) async {
    // The profile row is created by the on_auth_user_created database
    // trigger (migration 20261031000000_profile_creation_trigger.sql), which
    // also runs for confirmation-required sign-ups where no session exists
    // yet (#43). Do NOT insert from the client: with a null session the
    // INSERT is rejected by RLS (42501) and aborts the whole sign-up flow.
    final response = await client.auth.signUp(
      email: email,
      password: password,
      data: {'username': username},
    );
    return response;
  }

  static Future<AuthResponse> signIn(
    String email,
    String password,
  ) async {
    final response = await client.auth.signInWithPassword(
      email: email,
      password: password,
    );
    return response;
  }

  static Future<bool> signInWithOAuth(OAuthProvider provider) =>
      client.auth.signInWithOAuth(
        provider,
        redirectTo: oauthRedirectUrl(),
      );

  static Future<bool> signInWithX() => client.auth.signInWithOAuth(
        OAuthProvider.twitter,
        redirectTo: oauthRedirectUrl(),
      );

  static Future<bool> signInWithGoogle() => client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: oauthRedirectUrl(),
      );

  static Future<bool> signInWithGitHub() => client.auth.signInWithOAuth(
        OAuthProvider.github,
        redirectTo: oauthRedirectUrl(),
      );

  static Future<void> signOut() {
    passwordRecoveryPending.value = false;
    // Drop the shared realtime caches so a subsequent sign-in doesn't inherit
    // the previous session's channels/controllers. Keeps the per-user keys
    // honest even if the app process outlives the session.
    _conversationStreamCache.clear();
    for (final controller in _messageStreams.values) {
      unawaited(controller.close());
    }
    _messageStreams.clear();
    _messageRefreshHandlers.clear();
    _messageLastRows.clear();
    return client.auth.signOut();
  }

  static Future<void> signOutOtherSessions() =>
      client.auth.signOut(scope: SignOutScope.others);

  /// Re-authenticates the signed-in user by verifying their current password.
  static Future<void> reauthenticateWithPassword(String currentPassword) async {
    final email = currentUser?.email;
    if (email == null || email.isEmpty) {
      throw StateError('Sign in again before continuing.');
    }
    await client.auth.signInWithPassword(
      email: email,
      password: currentPassword,
    );
  }

  // MFA (TOTP)
  static bool needsMfaChallenge() {
    if (currentUser == null || client.auth.currentSession == null) {
      return false;
    }
    try {
      final aal = client.auth.mfa.getAuthenticatorAssuranceLevel();
      return aal.currentLevel == AuthenticatorAssuranceLevels.aal1 &&
          aal.nextLevel == AuthenticatorAssuranceLevels.aal2;
    } catch (_) {
      return false;
    }
  }

  /// Re-checks whether a TOTP challenge is still required *right now* for
  /// the current session, returning a message to refuse the submit if not.
  /// Returns `null` when the challenge is still valid and can proceed.
  ///
  /// This closes the TOCTOU gap between the gate's `needsMfaChallenge()`
  /// snapshot and `MfaChallengeScreen._verify()`: if the session signed
  /// out, expired, or was already upgraded to AAL2 meanwhile, we must not
  /// blindly accept a second factor.
  static String? authChallengeRefused() {
    if (currentUser == null || client.auth.currentSession == null) {
      return 'Your session ended. Please sign in again.';
    }
    try {
      final aal = client.auth.mfa.getAuthenticatorAssuranceLevel();
      if (aal.currentLevel == AuthenticatorAssuranceLevels.aal2) {
        // Already verified elsewhere; nothing to challenge.
        return null;
      }
      if (aal.currentLevel == AuthenticatorAssuranceLevels.aal1 &&
          aal.nextLevel == AuthenticatorAssuranceLevels.aal2) {
        return null; // Challenge still required — proceed.
      }
      return 'Two-factor verification is no longer required for this session.';
    } catch (_) {
      return 'Your session ended. Please sign in again.';
    }
  }

  static AuthMFAGetAuthenticatorAssuranceLevelResponse
      getAuthenticatorAssuranceLevel() =>
          client.auth.mfa.getAuthenticatorAssuranceLevel();

  static Future<AuthMFAListFactorsResponse> listMfaFactors() =>
      client.auth.mfa.listFactors();

  static Future<AuthMFAEnrollResponse> enrollTotp({
    String friendlyName = 'BRO Authenticator',
  }) =>
      client.auth.mfa.enroll(
        factorType: FactorType.totp,
        friendlyName: friendlyName,
      );

  static Future<AuthMFAVerifyResponse> verifyTotp({
    required String factorId,
    required String code,
  }) =>
      client.auth.mfa.challengeAndVerify(
        factorId: factorId,
        code: code.trim(),
      );

  static Future<AuthMFAUnenrollResponse> unenrollMfaFactor(String factorId) =>
      client.auth.mfa.unenroll(factorId);

  static Future<void> signOutLocally() =>
      client.auth.signOut(scope: SignOutScope.local);

  /// Permanently removes the signed-in account through the trusted backend.
  /// The caller handles local device cleanup and local sign-out after success.
  static Future<void> deleteCurrentAccount() async {
    if (currentUser == null || client.auth.currentSession == null) {
      throw StateError('Sign in again before deleting your account.');
    }
    if (_cloudStorageUrl.isNotEmpty) {
      await _storagePost(
        '/delete-account-data',
        jsonBody: {'confirmation': 'DELETE'},
      );
    }
    await client.functions.invoke(
      'delete-account',
      body: {'confirmation': 'DELETE'},
    );
  }

  static User? get currentUser => client.auth.currentUser;
  static Stream<AuthState> get authStateChanges =>
      client.auth.onAuthStateChange;

  // Re-send the email confirmation link for an unconfirmed account.
  static Future<void> resendConfirmation(String email) =>
      client.auth.resend(type: OtpType.signup, email: email);

  // Send a password-reset email. The recovery link lands on the configured
  // site URL / deep link with a recovery session; AuthGate / BroApp routes
  // AuthChangeEvent.passwordRecovery to /reset-password.
  static Future<void> resetPasswordForEmail(String email) =>
      client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: passwordResetRedirectUrl(),
      );

  // Profiles
  static Future<Profile?> getProfile(String uid) async {
    final res = await client
        .from('visible_profiles')
        .select()
        .eq('id', uid)
        .maybeSingle();
    return res != null ? Profile.fromJson(res) : null;
  }

  static Future<Profile?> getProfileByUsername(String username) async {
    final res = await client
        .from('visible_profiles')
        .select()
        .eq('username', username)
        .maybeSingle();
    return res != null ? Profile.fromJson(res) : null;
  }

  static Future<List<Profile>> searchUsers(String query,
      {int limit = 20}) async {
    if (limit <= 0) return [];
    final term = sanitizeSearchTerm(query);
    // Keep the explicit empty-query behavior used by the Close Friends picker.
    if (term.isEmpty && query.trim().isNotEmpty) return [];

    var request = client.from('visible_profiles').select();
    final me = currentUser?.id;
    if (me != null) request = request.neq('id', me);
    if (term.isEmpty) {
      final rows = await request.order('username').limit(limit);
      return rows.map(Profile.fromJson).toList();
    }

    // Fetch prefixes independently so a crowded contains result cannot push
    // all username completions beyond the server-side limit. Multiword and
    // non-username queries only need the normal name search.
    final contains = request
        .or('username.ilike.%$term%,display_name.ilike.%$term%')
        .order('username')
        .limit(limit);
    final prefixTerm = term.replaceAll('_', r'\_');
    final results = await Future.wait([
      if (RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(term))
        request
            .ilike('username', '$prefixTerm%')
            .order('username')
            .limit(limit),
      contains,
    ]);
    return rankPeopleSearchResults(
      results.expand((rows) => rows.map(Profile.fromJson)),
      term,
      limit: limit,
    );
  }

  /// Ranked friend suggestions for the "People you may know" strip.
  ///
  /// The ranked RPC only returns people with mutual connections, followers,
  /// or close friends. For a fresh account (or one whose contacts are all
  /// existing DM peers) that set is empty, so fall back to the unranked
  /// "all" category, which still excludes existing DM peers.
  static Future<List<FriendSuggestion>> getFriendSuggestions(
      {int limit = 20, int offset = 0}) async {
    try {
      final res = await client.rpc('get_friend_suggestions', params: {
        'p_limit': limit,
        'p_offset': offset,
      });
      var results = (res as List)
          .map((e) => FriendSuggestion.fromJson(e as Map<String, dynamic>))
          .toList();
      debugPrint('getFriendSuggestions -> ${results.length} results');
      if (results.isEmpty && offset == 0) {
        final fallback = await client.rpc('get_friend_suggestions_by_category',
            params: {'p_category': 'all', 'p_limit': limit});
        results = (fallback as List)
            .map((e) => FriendSuggestion.fromJson(e as Map<String, dynamic>))
            .toList();
        debugPrint(
            'getFriendSuggestions fallback -> ${results.length} results');
      }
      return results;
    } catch (e) {
      debugPrint('getFriendSuggestions failed: $e');
      rethrow;
    }
  }

  static Future<List<FriendSuggestion>> getFriendSuggestionsByCategory(
      String category,
      {int limit = 10}) async {
    try {
      final res =
          await client.rpc('get_friend_suggestions_by_category', params: {
        'p_category': category,
        'p_limit': limit,
      });
      debugPrint(
          'getFriendSuggestionsByCategory("$category") -> ${(res as List).length} results');
      return res
          .map((e) => FriendSuggestion.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('getFriendSuggestionsByCategory("$category") failed: $e');
      rethrow;
    }
  }

  static Future<void> updateProfile(
      {required String username, required String displayName}) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    await client.from('profiles').update({
      'username': username.trim(),
      'display_name': displayName.trim().isEmpty ? null : displayName.trim(),
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', me.id);
    await client.auth
        .updateUser(UserAttributes(data: {'username': username.trim()}));
  }

  static Future<void> updateProfileDetails({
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
  }) async {
    final updates = profileDetailsUpdatePayload(
      updatedAt: DateTime.now(),
      about: about,
      photoVisibility: photoVisibility,
      statusVisibility: statusVisibility,
      aboutVisibility: aboutVisibility,
      readReceiptsEnabled: readReceiptsEnabled,
      defaultMessageExpiry: defaultMessageExpiry,
      autoLockTimer: autoLockTimer,
      gamePlatform: gamePlatform,
      gameUsername: gameUsername,
      gameStatus: gameStatus,
      gameVisibility: gameVisibility,
      clearDefaultMessageExpiry: clearDefaultMessageExpiry,
      clearAutoLockTimer: clearAutoLockTimer,
    );
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    try {
      await client.from('profiles').update(updates).eq('id', me.id);
    } on PostgrestException catch (e) {
      // Handle case where auto_lock_timer column doesn't exist yet (pre-migration)
      if (e.code == '42703' && updates.containsKey('auto_lock_timer')) {
        // Column doesn't exist - retry without it
        updates.remove('auto_lock_timer');
        await client.from('profiles').update(updates).eq('id', me.id);
      } else {
        rethrow;
      }
    }
  }

  /// Save the gaming profile: handle, platform, current game, and visibility.
  ///
  /// Always writes all four columns (nulls included) so the editor can clear
  /// them. Callers must send a consistent set — a platform implies a handle,
  /// matching `profiles_game_username_check`.
  static Future<void> updateGameProfile({
    String? platform,
    String? username,
    String? status,
    required String visibility,
  }) async {
    final me = currentUser;
    if (me == null) return;
    await client.from('profiles').update({
      'game_platform': platform,
      'game_username': username,
      'game_status': status,
      'game_visibility': visibility,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', me.id);
  }

  static Future<void> updateProfileTheme(ProfileTheme theme) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final updates = <String, dynamic>{
      ...theme.toJson(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    await client.from('profiles').update(updates).eq('id', me.id);
  }

  // Digital avatar (issue #74)
  //
  // The config lives in `profiles.avatar_config` (jsonb). Reads go through a
  // SECURITY DEFINER function because `profiles` itself is not selectable by
  // clients; the function re-applies the same photo_visibility masking used by
  // the `visible_profiles` view so a hidden avatar stays hidden.
  static Future<AvatarConfig> getDigitalAvatarConfig(String uid) async {
    final res = await client.rpc('digital_avatar_config', params: {'uid': uid});
    return AvatarConfig.fromStorage(res);
  }

  static Future<void> setDigitalAvatarConfig(AvatarConfig config) async {
    await client
        .rpc('set_digital_avatar_config', params: {'cfg': config.toJson()});
  }

  static String profileMediaUrl(String objectPath) {
    if (objectPath.startsWith('http://') || objectPath.startsWith('https://')) {
      return objectPath;
    }
    return client.storage.from('profile-media').getPublicUrl(objectPath);
  }

  static Future<String> uploadProfileCover(
      Uint8List bytes, String filename) async {
    if (bytes.length > 10 * 1024 * 1024) {
      throw ArgumentError('Profile cover images must be 10 MB or smaller.');
    }
    final extension = path.extension(filename).toLowerCase();
    final contentType = switch (extension) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      _ => throw ArgumentError('Choose a JPEG, PNG, or WebP cover image.'),
    };
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final objectPath =
        '${me.id}/cover${extension.isEmpty ? '.jpg' : extension}';
    await client.storage.from('profile-media').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            upsert: true,
            cacheControl: '3600',
            contentType: contentType,
          ),
        );
    return objectPath;
  }

  static Future<String> uploadProfileMusic(
      Uint8List bytes, String filename) async {
    if (bytes.length > 15 * 1024 * 1024) {
      throw ArgumentError('Profile music must be 15 MB or smaller.');
    }
    final extension = path.extension(filename).toLowerCase();
    final contentType = switch (extension) {
      '.mp3' => 'audio/mpeg',
      '.m4a' => 'audio/mp4',
      '.aac' => 'audio/aac',
      '.wav' => 'audio/wav',
      '.ogg' => 'audio/ogg',
      '.webm' => 'audio/webm',
      _ => throw ArgumentError(
          'Choose an MP3, M4A, AAC, WAV, OGG, or WebM audio file.'),
    };
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final objectPath =
        '${me.id}/profile-music${extension.isEmpty ? '.mp3' : extension}';
    await client.storage.from('profile-media').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            upsert: true,
            cacheControl: '3600',
            contentType: contentType,
          ),
        );
    return objectPath;
  }

  static Future<void> recordLastSeen() async {
    try {
      await client.rpc('record_last_seen');
    } catch (_) {}
  }

  /// Whether the current user has an approved follow edge to [userId].
  /// For private accounts this is only true after the target approves.
  static Future<bool> isFollowing(String userId) async {
    final me = currentUser;
    if (me == null) return false;
    final row = await client
        .from('user_follows')
        .select('followed_id')
        .eq('follower_id', me.id)
        .eq('followed_id', userId)
        .maybeSingle();
    return row != null;
  }

  /// Whether the current user has a pending (unapproved) follow request to [userId].
  static Future<bool> hasPendingFollowRequest(String userId) async {
    final me = currentUser;
    if (me == null) return false;
    try {
      final result = await client.rpc(
        'check_follow_request',
        params: {'p_target_id': userId},
      );
      return result == true;
    } catch (_) {
      return false;
    }
  }

  static Future<Set<String>> getFollowedUserIds(List<String> userIds) async {
    final me = currentUser?.id;
    if (me == null || userIds.isEmpty) return <String>{};
    final rows = await client
        .from('user_follows')
        .select('followed_id')
        .eq('follower_id', me)
        .inFilter('followed_id', userIds);
    return rows.map((row) => row['followed_id'] as String).toSet();
  }

  /// Follow/unfollow [userId], honoring the target's privacy setting.
  ///
  /// For public accounts: inserts/removes the follow edge directly.
  /// For private accounts: requesting follow inserts into `follow_requests`
  /// (pending); unfollowing cancels the request or removes the edge.
  static Future<void> setFollowing(String userId, bool follow) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    // The server reads the target's privacy setting and block list, and
    // performs follow/request/unfollow atomically. No client-side privacy
    // probe (which could be bypassed) is involved any more.
    await SocialConnections.setFollow(userId, follow);
  }

  /// Approve a pending follow request from [requesterId] (target's action).
  static Future<void> approveFollowRequest(String requesterId) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    await client.rpc('approve_follow_request', params: {
      'p_target_id': me.id,
      'p_requester_id': requesterId,
    });
  }

  /// Deny a pending follow request from [requesterId] (target's action).
  static Future<void> denyFollowRequest(String requesterId) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    await client.rpc('deny_follow_request', params: {
      'p_target_id': me.id,
      'p_requester_id': requesterId,
    });
  }

  /// Cancel the current user's own pending follow request to [targetId].
  static Future<void> cancelFollowRequest(String targetId) async {
    await client
        .rpc('cancel_follow_request', params: {'p_target_id': targetId});
  }

  /// Remove [followerId] from the current user's followers.
  static Future<void> removeFollower(String followerId) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    await client.rpc('remove_follower', params: {'p_follower_id': followerId});
  }

  /// Incoming follow requests for the current user (people who requested to follow).
  static Future<Result<List<Map<String, dynamic>>>> getIncomingFollowRequests({
    int? limit,
    int? offset,
    String? search,
  }) async {
    try {
      final rows = await client.rpc('get_incoming_follow_requests', params: {
        'p_limit': (limit ?? 30).clamp(1, 100).toInt(),
        'p_offset': (offset ?? 0).clamp(0, 100000).toInt(),
        'p_search': sanitizeSearchTerm(search ?? ''),
      });
      final maps = (rows as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      return Ok(await attachVisibleAvatarConfigs(
        maps,
        userKey: 'requester_id',
        configKey: 'avatar_config',
      ));
    } catch (e) {
      _logUnexpected('getIncomingFollowRequests', e);
      return Err(e);
    }
  }

  /// Outgoing follow requests (people the current user requested but who
  /// haven't approved yet on private accounts).
  static Future<Result<List<Map<String, dynamic>>>> getOutgoingFollowRequests({
    int? limit,
    int? offset,
    String? search,
  }) async {
    try {
      final rows = await client.rpc('get_outgoing_follow_requests', params: {
        'p_limit': (limit ?? 30).clamp(1, 100).toInt(),
        'p_offset': (offset ?? 0).clamp(0, 100000).toInt(),
        'p_search': sanitizeSearchTerm(search ?? ''),
      });
      final maps = (rows as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      return Ok(await attachVisibleAvatarConfigs(
        maps,
        userKey: 'target_id',
        configKey: 'avatar_config',
      ));
    } catch (e) {
      _logUnexpected('getOutgoingFollowRequests', e);
      return Err(e);
    }
  }

  /// Attach only avatar configuration exposed by the privacy-aware profile
  /// view. The lookup is optional decoration: profile reads must not make an
  /// otherwise usable list unavailable during a rolling deploy.
  static Future<List<Map<String, dynamic>>> attachVisibleAvatarConfigs(
    List<Map<String, dynamic>> rows, {
    required String userKey,
    required String configKey,
  }) async {
    if (rows.isEmpty) return rows;
    final ids = rows
        .map((row) => row[userKey])
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return rows;
    try {
      final profileRows = await client
          .from('visible_profiles')
          .select('id,avatar_config')
          .filter('id', 'in', ids);
      final configs = <String, dynamic>{};
      for (final raw in profileRows) {
        final profile = Map<String, dynamic>.from(raw as Map);
        configs[profile['id'] as String] = profile['avatar_config'];
      }
      return [
        for (final row in rows)
          if (row[userKey] is String && configs.containsKey(row[userKey]))
            {...row, configKey: configs[row[userKey]]}
          else
            row,
      ];
    } catch (_) {
      return rows;
    }
  }

  static void _logUnexpected(String where, Object error) {
    debugPrint('Supa.$where failed: $error');
  }

  static Future<Result<int>> _connectionCount(
      String userId, String direction) async {
    try {
      final result = await client.rpc('count_user_connections', params: {
        'p_user_id': userId,
        'p_direction': direction,
      });
      return Ok((result as num?)?.toInt() ?? 0);
    } catch (e) {
      _logUnexpected('_connectionCount', e);
      return Err(e);
    }
  }

  static Future<Result<int>> getFollowersCount(String userId) =>
      _connectionCount(userId, 'followers');

  static Future<Result<int>> getFollowingCount(String userId) =>
      _connectionCount(userId, 'following');

  static Future<Result<List<Profile>>> _connections(
      String userId, String direction,
      {int? limit, int? offset, String? search}) async {
    try {
      final rows = await client.rpc('search_user_connections', params: {
        'p_user_id': userId,
        'p_direction': direction,
        'p_search': sanitizeSearchTerm(search ?? ''),
        'p_limit': (limit ?? 30).clamp(1, 100).toInt(),
        'p_offset': (offset ?? 0).clamp(0, 100000).toInt(),
      });
      return Ok((rows as List)
          .map((row) => Profile.fromJson(row as Map<String, dynamic>))
          .toList());
    } catch (e) {
      _logUnexpected('_connections', e);
      return Err(e);
    }
  }

  static Future<Result<List<Profile>>> getFollowers(String userId,
      {int? limit, int? offset, String? search}) async {
    return _connections(userId, 'followers',
        limit: limit, offset: offset, search: search);
  }

  static Future<Result<List<Profile>>> getFollowing(String userId,
      {int? limit, int? offset, String? search}) async {
    return _connections(userId, 'following',
        limit: limit, offset: offset, search: search);
  }

  static Future<List<String>> getCloseFriendIds() async {
    final me = currentUser;
    if (me == null) return [];
    final rows = await client
        .from('close_friend_members')
        .select('friend_id')
        .eq('owner_id', me.id);
    return (rows as List).map((row) => row['friend_id'] as String).toList();
  }

  static Future<void> setCloseFriend(String friendId, bool selected) async {
    final me = currentUser;
    if (me == null || me.id == friendId) return;
    if (selected) {
      await client.from('close_friend_members').upsert({
        'owner_id': me.id,
        'friend_id': friendId,
      }, onConflict: 'owner_id,friend_id');
    } else {
      await client
          .from('close_friend_members')
          .delete()
          .eq('owner_id', me.id)
          .eq('friend_id', friendId);
    }
  }

  // Statuses
  static Future<void> createStatus({
    String? content,
    String? mediaPath,
    String? mediaType,
    String? mood,
    String privacy = 'contacts',
    String? imageDescription,
    String? backgroundStyle,
    String? backgroundColor,
    String? textAlign,
    double mediaScale = 1.0,
    double mediaOffsetX = 0.0,
    double mediaOffsetY = 0.0,
  }) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final payload = <String, dynamic>{
      'user_id': me.id,
      if (content != null && content.trim().isNotEmpty)
        'content': content.trim(),
      if (mediaPath != null) 'media_path': mediaPath,
      if (mediaType != null) 'media_type': mediaType,
      if (mood != null && mood.trim().isNotEmpty) 'mood': mood.trim(),
      if (backgroundStyle != null && backgroundStyle.trim().isNotEmpty)
        'background_style': backgroundStyle.trim(),
      if (backgroundColor != null && backgroundColor.trim().isNotEmpty)
        'background_color': backgroundColor.trim(),
      if (textAlign != null && textAlign.trim().isNotEmpty)
        'text_align': textAlign.trim(),
      // Framing (#243): persisted for photo media so the viewer matches the
      // composer preview. Defaults are the identity transform.
      if (mediaPath != null && mediaType == 'image') ...{
        'media_scale': mediaScale,
        'media_offset_x': mediaOffsetX,
        'media_offset_y': mediaOffsetY,
      },
      'privacy': privacy,
    };
    final description = imageDescription?.trim();
    if (description != null && description.isNotEmpty) {
      payload['image_description'] = description;
      try {
        await client.from('statuses').insert(payload);
        return;
      } on PostgrestException catch (e) {
        // Only retry for a genuinely older schema without the optional alt-text
        // column. RLS, lifetime-trigger, validation, and network failures must
        // reach the caller instead of silently posting without the description.
        final missingColumn =
            (e.code == '42703' || e.code == 'PGRST204') &&
            e.message.toLowerCase().contains('image_description');
        if (!missingColumn) rethrow;
        payload.remove('image_description');
      }
    }
    await client.from('statuses').insert(payload);
  }

  /// Watch active statuses with live updates. Errors on the realtime channel
  /// propagate to the caller so the UI can show a retryable state (#172).
  /// Optional profile enrichment (avatar, display name) is best-effort:
  /// a transient failure to fetch profiles will not reject the stream — the
  /// statuses still render with fallback labels.
  static Stream<List<StatusPost>> watchStatuses() {
    return client
            .from('statuses')
            .stream(primaryKey: ['id'])
            .order('created_at', ascending: false)
            .asyncMap((rows) async {
              final now = DateTime.now();
              final activeRows = rows.where((r) {
                final exp = DateTime.tryParse(r['expires_at'] as String? ?? '');
                return exp != null && exp.isAfter(now);
              }).toList();

              // Profile enrichment is optional: a transient auth glitch on the
              // sub-query must not reject the whole feed. The catch block below
              // falls back to rendering statuses without avatars/names.
              Map<String, Map<String, dynamic>> profilesMap =
                  <String, Map<String, dynamic>>{};
              try {
                final userIds = activeRows
                    .map((r) => r['user_id'] as String)
                    .toSet()
                    .toList();
                if (userIds.isNotEmpty) {
                  final profs = await client
                      .from('visible_profiles')
                      .select()
                      .filter('id', 'in', userIds);
                  for (final p in profs as List) {
                    profilesMap[p['id'] as String] = p as Map<String, dynamic>;
                  }
                }
              } catch (_) {
                // Profile enrichment is best-effort. Statuses still render without
                // avatars/names when the enrichment query fails.
              }

              return activeRows.map((r) {
                final rowWithProfile = Map<String, dynamic>.from(r);
                rowWithProfile['profiles'] = profilesMap[r['user_id']];
                return StatusPost.fromJson(rowWithProfile);
              }).toList();
            })
        // Channel errors propagate so the UI can surface them (#172).
        ;
  }

  /// One-shot fetch of active statuses via a plain REST query.
  /// Used where a realtime stream is overkill or unreliable (e.g. the viewer).
  static Future<List<StatusPost>> fetchStatusesOnce() async {
    final rows = await client
        .from('statuses')
        .select()
        .order('created_at', ascending: false);
    final now = DateTime.now();
    final activeRows = rows.where((r) {
      final exp = DateTime.tryParse(r['expires_at'] as String? ?? '');
      return exp != null && exp.isAfter(now);
    }).toList();
    final userIds =
        activeRows.map((r) => r['user_id'] as String).toSet().toList();
    final profilesMap = <String, Map<String, dynamic>>{};
    if (userIds.isNotEmpty) {
      try {
        final profs = await client
            .from('visible_profiles')
            .select()
            .filter('id', 'in', userIds);
        for (final p in profs as List) {
          profilesMap[p['id'] as String] = p as Map<String, dynamic>;
        }
      } catch (_) {
        // Profiles are decorative here; statuses still render without them.
      }
    }
    return activeRows.map((r) {
      final rowWithProfile = Map<String, dynamic>.from(r);
      rowWithProfile['profiles'] = profilesMap[r['user_id']];
      return StatusPost.fromJson(rowWithProfile);
    }).toList();
  }

  static Future<void> deleteStatus(String statusId) async {
    await client.from('statuses').delete().eq('id', statusId);
  }

  /// Record a view for a status (upsert to handle duplicate views gracefully)
  static Future<void> recordStatusView(String statusId) async {
    final me = currentUser;
    if (me == null) return;
    try {
      await client.from('status_views').upsert(
        {
          'status_id': statusId,
          'viewer_id': me.id,
          'viewed_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'status_id,viewer_id',
        ignoreDuplicates: true,
      );
    } catch (_) {
      // Silently fail - view tracking is best-effort
    }
  }

  /// Get view count for a status
  static Future<int> getStatusViewCount(String statusId) async {
    try {
      final res = await client
          .from('status_views')
          .select('id')
          .eq('status_id', statusId);
      return (res as List).length;
    } catch (_) {
      return 0;
    }
  }

  /// Get viewers for a status (for the owner)
  static Future<List<Profile>> getStatusViewers(String statusId) async {
    try {
      final rows = await client
          .from('status_views')
          .select('viewer_id')
          .eq('status_id', statusId);
      final ids = (rows as List).map((r) => r['viewer_id'] as String).toList();
      if (ids.isEmpty) return [];
      final profs = await client
          .from('visible_profiles')
          .select()
          .filter('id', 'in', ids);
      return (profs as List)
          .map((p) => Profile.fromJson(p as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<String> uploadStatusMedia(
      Uint8List bytes, String filename, {String? kind}) async {
    // Keep [filename] for caller compatibility, but never trust it for the
    // stored format: renamed files must still get their real MIME and extension.
    final plan = StatusMediaPlan.forBytes(bytes, kind: kind);
    if (bytes.length > plan.maxBytes) {
      throw ArgumentError(_tooLargeMessage(plan));
    }
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final uid = me.id;
    // Status media lives in a private bucket (#169); access goes through
    // signed URLs so only the owner and authorized viewers can read it.
    final objectPath = '$uid/${const Uuid().v4()}${plan.extension}';
    await client.storage.from('status-media').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            upsert: false,
            cacheControl: '3600',
            contentType: plan.contentType,
          ),
        );
    return objectPath;
  }

  static String _tooLargeMessage(StatusMediaPlan plan) {
    return switch (plan.kind) {
      'video' => 'Status videos must be 20 MB or smaller.',
      'audio' => 'Status voice notes must be 5 MB or smaller.',
      _ => 'Status photos must be 5 MB or smaller.',
    };
  }

  /// Signed URL for status media stored in the private `status-media` bucket.
  ///
  /// Legacy rows may still hold a full public URL; those pass through. Object
  /// paths get a signed URL — Supabase Storage verifies on every request that
  /// the caller's token grants read access, so only the owner and currently
  /// authorized viewers of an active status can actually fetch the bytes
  /// (enforced by the bucket's RLS policies, #169).
  static Future<String?> statusMediaUrl(String? mediaPath) async {
    if (mediaPath == null || mediaPath.trim().isEmpty) return null;
    if (mediaPath.startsWith('http://') || mediaPath.startsWith('https://')) {
      return mediaPath;
    }
    return client.storage.from('status-media').createSignedUrl(mediaPath, 3600);
  }

  // Conversation lock
  static Future<bool> isConversationLocked(String conversationId) async {
    final me = currentUser;
    if (me == null) return false;
    final res = await client
        .from('conversation_locks')
        .select('conversation_id')
        .eq('conversation_id', conversationId)
        .eq('user_id', me.id)
        .maybeSingle();
    return res != null;
  }

  static Future<void> setConversationLocked(
      String conversationId, bool locked) async {
    final me = currentUser;
    if (me == null) return;
    if (locked) {
      await client.from('conversation_locks').upsert({
        'conversation_id': conversationId,
        'user_id': me.id,
      }, onConflict: 'conversation_id,user_id');
    } else {
      await client
          .from('conversation_locks')
          .delete()
          .eq('conversation_id', conversationId)
          .eq('user_id', me.id);
    }
  }

  static Future<void> updateChatBackground(String background,
      {String? imagePath}) async {
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    await client.from('profiles').update({
      'chat_background': background,
      'chat_background_image_path': imagePath,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', me.id);
  }

  static Future<List<Conversation>> refreshConversations() =>
      fetchConversations();

  static Future<String> uploadChatBackground(
      Uint8List bytes, String filename) async {
    if (bytes.length > 10 * 1024 * 1024) {
      throw ArgumentError('Chat background images must be 10 MB or smaller.');
    }
    final extension = path.extension(filename).toLowerCase();
    final contentType = switch (extension) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      _ => throw ArgumentError('Choose a JPEG, PNG, WebP, or GIF image.'),
    };
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final objectPath =
        '${me.id}/background${extension.isEmpty ? '.jpg' : extension}';
    if (_cloudStorageUrl.isNotEmpty) {
      final uploaded = await _storagePost('/upload/background',
          bytes: bytes, contentType: contentType);
      return uploaded['path'] as String;
    } else {
      await client.storage.from('chat-backgrounds').uploadBinary(
          objectPath, bytes,
          fileOptions: FileOptions(
              contentType: contentType, upsert: true, cacheControl: '3600'));
    }
    return objectPath;
  }

  static Future<String> chatBackgroundUrl(String objectPath) async {
    // Create signed URL with 1 hour expiry (fallback)
    // For longer expiry, the storage API would need a newer version
    if (_cloudStorageUrl.isNotEmpty) {
      return (await _storagePost('/sign', query: {'key': objectPath}))['url']
          as String;
    }
    return client.storage
        .from('chat-backgrounds')
        .createSignedUrl(objectPath, 3600);
  }

  static Future<String> uploadAvatar(Uint8List bytes) async {
    final uid = currentUser?.id;
    if (uid == null) throw StateError('Sign in to change your profile photo.');
    final format = await validateAvatarImage(bytes);
    if (currentUser?.id != uid) {
      throw StateError('Your session changed. Try again.');
    }

    // profiles has no SELECT grant (privacy masking lives in visible_profiles).
    final profile = await client
        .from('visible_profiles')
        .select('avatar_url')
        .eq('id', uid)
        .single();
    if (currentUser?.id != uid) {
      throw StateError('Your session changed. Try again.');
    }
    final bucket = client.storage.from('avatars');
    final previous = managedAvatarPath(
      profile['avatar_url'] as String?,
      bucket.getPublicUrl('$uid/'),
      uid,
    );
    final objectPath = '$uid/avatar-${const Uuid().v4()}.${format.extension}';
    await bucket.uploadBinary(
      objectPath,
      bytes,
      fileOptions:
          FileOptions(cacheControl: '3600', contentType: format.contentType),
    );
    final url = bucket.getPublicUrl(objectPath);
    try {
      if (currentUser?.id != uid) {
        throw StateError('Your session changed. Try again.');
      }
      // Returning the row confirms the update wasn't silently filtered by RLS.
      await client
          .from('profiles')
          .update({
            'avatar_url': url,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', uid)
          .select('id')
          .single();
    } on PostgrestException catch (error) {
      // A rejected write must not replace the existing photo. Don't delete on
      // ambiguous network errors, since the database may have committed it.
      if (currentUser?.id == uid &&
          (error.code == '42501' || error.code == 'PGRST116')) {
        unawaited(_cleanUpAvatar(objectPath));
      }
      rethrow;
    }
    if (previous != null && currentUser?.id == uid) {
      unawaited(_cleanUpAvatar(previous));
    }
    triggerConversationRefresh();
    return url;
  }

  static Future<void> _cleanUpAvatar(String objectPath) async {
    try {
      await client.storage.from('avatars').remove([objectPath]);
    } catch (_) {
      // Cleanup is best effort. It must not mask the result of the profile write.
    }
  }

  static Future<Map<String, dynamic>> uploadAttachment(String conversationId,
      Uint8List bytes, String filename, String mimeType) async {
    if (chatAttachmentTooLarge(bytes.length)) {
      throw ArgumentError('Files must be 20 MB or smaller.');
    }
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final uid = me.id;
    final id = const Uuid().v4();
    final safeName =
        path.basename(filename).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    var objectPath = '$conversationId/$uid/$id-$safeName';
    if (_cloudStorageUrl.isNotEmpty) {
      final uploaded = await _storagePost('/upload/attachment',
          query: {'conversation': conversationId, 'name': safeName},
          bytes: bytes,
          contentType: mimeType);
      objectPath = uploaded['path'] as String;
    } else {
      await client.storage.from('chat-files').uploadBinary(
            objectPath,
            bytes,
            fileOptions: FileOptions(contentType: mimeType, upsert: false),
          );
    }
    return {
      'kind': mimeType.startsWith('image/')
          ? 'image'
          : (mimeType.startsWith('video/') ? 'video' : 'file'),
      'name': filename,
      'path': objectPath,
      'mime': mimeType,
      'size': bytes.length,
    };
  }

  /// Best-effort removal of a stored object. Callers delete the DB row first;
  /// a failed storage cleanup must never roll back the successful DB delete.
  static Future<void> deleteAttachment(String objectPath) async {
    try {
      if (_cloudStorageUrl.isNotEmpty) {
        await _storagePost('/delete', query: {'key': objectPath});
        return;
      }
      await client.storage.from('chat-files').remove([objectPath]);
    } catch (e) {
      debugPrint('deleteAttachment cleanup failed: $e');
    }
  }

  /// Extract attachment path from message content (format: 'attachment:{json}')
  /// and delete the corresponding storage object. Best-effort; failures logged.
  static Future<void> _cleanupAttachmentFromContent(String content) async {
    if (!content.startsWith('attachment:')) return;
    try {
      final jsonStr = content.substring('attachment:'.length);
      final attachment = jsonDecode(jsonStr) as Map<String, dynamic>;
      final objectPath = attachment['path'] as String?;
      if (objectPath != null) {
        await deleteAttachment(objectPath);
      }
    } catch (e) {
      debugPrint('_cleanupAttachmentFromContent failed: $e');
    }
  }

  static Future<String> attachmentUrl(String objectPath) async {
    if (_cloudStorageUrl.isNotEmpty) {
      return (await _storagePost('/sign', query: {'key': objectPath}))['url']
          as String;
    }
    return client.storage.from('chat-files').createSignedUrl(objectPath, 3600);
  }

  /// Download a GIF from a Giphy URL and upload it to storage.
  ///
  /// The URL is restricted to Giphy's media hosts, the response is size and
  /// content-type checked, and the bytes must start with a GIF signature so a
  /// compromised or hijacked proxy cannot upload arbitrary files.
  static bool isSupportedGifUrl(String url) {
    final parsed = Uri.tryParse(url);
    return parsed != null &&
        parsed.scheme == 'https' &&
        parsed.host.toLowerCase().endsWith('.giphy.com');
  }

  static Future<Map<String, dynamic>> uploadAttachmentFromUrl(
      String conversationId, String url, String extension) async {
    if (!isSupportedGifUrl(url)) {
      throw Exception('GIF must be hosted on Giphy.');
    }
    if (extension.toLowerCase() != 'gif') {
      throw ArgumentError('Only GIFs can be fetched from a URL here.');
    }
    final parsed = Uri.parse(url);
    final owner = currentUser?.id;

    final client = http.Client();
    try {
      final response =
          await client.get(parsed).timeout(const Duration(seconds: 20));
      if (currentUser?.id != owner) throw StateError('Account changed');
      if (response.statusCode != 200) {
        throw Exception(
            'Failed to download attachment: ${response.statusCode}');
      }
      if (response.contentLength != null &&
          response.contentLength! > 10 * 1024 * 1024) {
        throw Exception('GIF is too large.');
      }
      final contentType =
          (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.isNotEmpty && !contentType.startsWith('image/gif')) {
        throw Exception('GIF download had an unexpected content type.');
      }
      final bytes = response.bodyBytes;
      final signature = String.fromCharCodes(bytes.take(4));
      if (signature != 'GIF8') {
        throw Exception('Downloaded file is not a GIF.');
      }
      final filename = 'download.$extension';
      final uploaded = await uploadAttachment(
          conversationId, bytes, filename, 'image/$extension');
      return uploaded;
    } finally {
      client.close();
    }
  }

  // Conversations
  static Future<List<dynamic>> fetchConversationPreviews() async {
    try {
      final dynamic result = await client.rpc('get_all_conversations_for_user');
      if (result is List) return formatConversationPreviews(result);
      return [];
    } on PostgrestException catch (e) {
      // Fallback: the group-aware RPC may not exist on production yet.
      // PGRST202 = function not found - expected until migrations deployed to production.
      // Do NOT send PGRST202 to Sentry as it creates noise; only capture unexpected errors.
      final msg = e.message.toLowerCase();
      if (msg.contains('not found') || msg.contains('pgrst202')) {
        debugPrint(
            'RPC gap (expected until migration deployed): get_all_conversations_for_user - ${e.message}');
        // Do NOT call Sentry.captureException for known migration gaps
        // Instead, fall back gracefully
        try {
          final fallback = await client.rpc('get_conversations_for_user');
          if (fallback is List) return formatConversationPreviews(fallback);
          return [];
        } catch (fb) {
          // Only capture truly unexpected fallback failures to Sentry
          final fallbackMsg = fb.toString().toLowerCase();
          if (!fallbackMsg.contains('not found') && !fallbackMsg.contains('pgrst202')) {
            Sentry.captureException(Exception(
                'Fallback RPC also failed unexpectedly: $fb'));
          }
          return [];
        }
      }
      // Unexpected error - capture to Sentry for debugging, then rethrow
      Sentry.captureException(Exception('fetchConversationPreviews failed: $e'));
      rethrow;
    } catch (e) {
      debugPrint('fetchConversationPreviews failed: $e');
      Sentry.captureException(
          Exception('fetchConversationPreviews failed: $e'));
      return [];
    }
  }

  /// Historical rows written while end-to-end encryption was enabled cannot be
  /// decrypted any more. Show an explicit placeholder instead of the raw
  /// envelope, both in the thread and in conversation previews.
  static String displayContent(String content, String? contentFormat) =>
      switch (contentFormat) {
        LegacyMessageCodec.plaintext => content,
        LegacyMessageCodec.unversioned => content,
        LegacyMessageCodec.signal =>
          '[Encrypted message from before encryption was disabled]',
        LegacyMessageCodec.poll => '📊 Poll',
        LegacyMessageCodec.gameChallenge => 'Game challenge',
        LegacyMessageCodec.watchParty => 'Watch party',
        _ => 'Unsupported message format',
      };

  /// Content for the interactive message thread. Poll bubbles need the original
  /// snapshot to render and vote; conversation-list previews still use
  /// [displayContent], which intentionally turns polls into a short label.
  static String messageContentForThread(
    String content,
    String? contentFormat, {
    bool forwarded = false,
  }) =>
      contentFormat == LegacyMessageCodec.poll && !forwarded
          ? content
          : displayContent(content, contentFormat);

  static List<dynamic> formatConversationPreviews(List<dynamic> rows) => [
        for (final raw in rows)
          if (raw is Map)
            {
              ...Map<String, dynamic>.from(raw),
              if (raw['last_message'] is String)
                'last_message': displayContent(
                  raw['last_message'] as String,
                  raw['last_message_format'] is String
                      ? raw['last_message_format'] as String
                      : null,
                ),
            }
          else
            raw,
      ];

  static Future<Conversation> getOrCreateDM(String otherUid) async {
    final me = currentUser?.id;
    if (me == null) throw StateError('Not authenticated');
    final existing = await client
        .rpc('get_or_create_dm', params: {'my_id': me, 'other_id': otherUid});
    final convId = existing as String;
    String? requestStatus;
    String? requestDirection;

    try {
      final state = await getConversationRequestState(convId);
      requestStatus = state['request_status'] as String?;
      requestDirection = state['request_direction'] as String?;
    } catch (e) {
      final missingRpc = e is PostgrestException &&
          (e.code == 'PGRST202' ||
              e.message.toLowerCase().contains('could not find the function'));
      if (!missingRpc) {
        // An unexpected failure must not turn an unknown request into a legacy
        // conversation with send/call privileges. The DM row is already
        // persisted; retrying getOrCreateDM will return it safely.
        _logUnexpected('getOrCreateDM request state', e);
        rethrow;
      }
      // A missing RPC is the expected pre-migration fallback.
    }

    try {
      final myProfile = await getProfile(me);
      if (myProfile != null &&
          myProfile.defaultMessageExpiry != null &&
          myProfile.defaultMessageExpiry! > Duration.zero) {
        final currentExp = await getMessageExpiry(convId);
        if (currentExp == null || currentExp == Duration.zero) {
          await setMessageExpiry(convId, myProfile.defaultMessageExpiry);
        }
      }
    } catch (e) {
      _logUnexpected('getOrCreateDM default expiry', e);
    }

    return Conversation(
      id: convId,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      peerId: otherUid,
      requestStatus: requestStatus,
      requestDirection: requestDirection,
    );
  }

  /// Returns the authoritative request state for a conversation. RPC table
  /// functions normally return a one-element list; accept a map as well for
  /// PostgREST configurations that unwrap scalar results.
  static Future<Map<String, dynamic>> getConversationRequestState(
      String conversationId) async {
    final dynamic result = await client.rpc('get_conversation_request_state',
        params: {'p_conversation_id': conversationId});
    final dynamic row = result is List
        ? (result.isEmpty ? null : result.first)
        : result;
    if (row is! Map) {
      throw StateError('Conversation request state was not returned');
    }
    return Map<String, dynamic>.from(row);
  }

  /// Compatibility helper for older callers. Contact status now means an
  /// accepted/shared conversation, never merely the existence of a pending DM.
  @Deprecated('Use getConversationRequestState for request-aware UI.')
  static Future<bool> areContacts(String userId1, String userId2) async {
    if (userId1 == userId2) return true;
    final me = currentUser?.id;
    if (me == null || userId1 != me) return false;
    try {
      final result = await client.rpc('shares_conversation',
          params: {'a': userId1, 'b': userId2});
      return result == true;
    } catch (_) {
      return false;
    }
  }

  @Deprecated('Requests are persisted by the server; no contact row is needed.')
  static Future<void> addContact(String contactId) async {
    assert(contactId.isNotEmpty);
  }

  static Future<void> acceptMessageRequest(
      String conversationId, [String? _peerId]) async {
    await client.rpc('accept_message_request',
        params: {'p_conversation_id': conversationId});
    triggerConversationRefresh();
  }

  static Future<void> declineMessageRequest(String conversationId) async {
    await client.rpc('decline_message_request',
        params: {'p_conversation_id': conversationId});
    triggerConversationRefresh();
  }

  static Stream<List<Map<String, dynamic>>> watchMessageRequests() {
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return _watchAllConversations(uid).map((conversations) => [
          for (final conversation
              in conversations.where((c) => c.isIncomingMessageRequest))
            <String, dynamic>{
              ...conversation.toJson(),
              'conversation_id': conversation.id,
            },
        ]);
  }

  static Future<List<Map<String, dynamic>>> fetchConversationRows() async {
    // The group-aware RPC is the preferred source; the older name is the
    // fallback for deploy windows before the migration is applied.
    try {
      final res = await client.rpc('get_all_conversations_for_user');
      if (res is List) return res.cast<Map<String, dynamic>>();
      return [];
    } on PostgrestException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('not found') || msg.contains('pgrst202')) {
        try {
          final fallback = await client.rpc('get_conversations_for_user');
          if (fallback is List) {
            return fallback.cast<Map<String, dynamic>>();
          }
          return [];
        } catch (fb) {
          final missingRpc = fb is PostgrestException &&
              (fb.code == 'PGRST202' ||
                  fb.message.toLowerCase().contains('not found') ||
                  fb.message.toLowerCase().contains('pgrst202'));
          if (!missingRpc) {
            // An empty successful response is meaningful; a network or server
            // failure is not. Let the stream emit its account-scoped cache.
            Sentry.captureException(Exception(
                'fetchConversationRows fallback also failed: $fb'));
            rethrow;
          }
          return [];
        }
      }
      Sentry.captureException(Exception('fetchConversationRows failed: $e'));
      rethrow;
    }
  }

  /// Orders conversations so the most recent message (or update) appears first.
  static List<Conversation> sortConversationsByRecent(
      List<Conversation> conversations) {
    final sorted = List<Conversation>.from(conversations);
    sorted.sort((a, b) {
      final aTime = a.lastMessageAt ?? a.updatedAt;
      final bTime = b.lastMessageAt ?? b.updatedAt;
      final byRecent = bTime.compareTo(aTime);
      if (byRecent != 0) return byRecent;
      return b.createdAt.compareTo(a.createdAt);
    });
    return sorted;
  }

  static List<Conversation> conversationsFromRows(
      List<Map<String, dynamic>> rows) {
    return sortConversationsByRecent(rows
        .map((r) => Conversation(
              id: r['conversation_id'] as String,
              createdAt: DateTime.parse(r['created_at'] as String),
              updatedAt: DateTime.parse(r['updated_at'] as String),
              peerId: r['peer_id'] as String?,
              peerUsername: r['peer_username'] as String?,
              peerDisplayName: r['peer_display_name'] as String?,
              peerAvatarUrl: r['peer_avatar_url'] as String?,
              peerAvatarConfig: r['peer_avatar_config'] == null
                  ? null
                  : AvatarConfig.fromStorage(r['peer_avatar_config']),
              lastMessage: r['last_message'] as String?,
              lastMessageAt: r['last_message_at'] == null
                  ? null
                  : DateTime.parse(r['last_message_at'] as String),
              unreadCount: (r['unread_count'] as num?)?.toInt() ?? 0,
              isLocked: (r['is_locked'] as bool?) ?? false,
              missedCallCount: (r['missed_call_count'] as num?)?.toInt() ?? 0,
              isGroup: r['is_group'] as bool? ?? false,
              groupId: r['group_id'] as String?,
              groupName: r['group_name'] as String?,
              groupAvatarPath: r['group_avatar_path'] as String?,
              isArchived: r['is_archived'] as bool? ?? false,
              requestStatus: r['request_status'] as String?,
              requestDirection: r['request_direction'] as String?,
            ))
        .toList());
  }

  /// Broadcast controller that triggers a conversation list refresh.
  /// Call [triggerConversationRefresh] to force an immediate refetch.
  static final _convRefreshController = StreamController<void>.broadcast();

  /// Trigger an immediate conversation list refresh.
  /// Call this after sending a message or any operation that changes
  /// the conversation list so the sender's chat list updates right away.
  static void triggerConversationRefresh() {
    _convRefreshController.add(null);
  }

  /// Fetch all rows, including incoming requests, for the shared realtime
  /// stream. Normal conversation consumers use [fetchConversations] below.
  static Future<List<Conversation>> fetchAllConversations() async {
    final rows = await fetchConversationRows();
    final formatted = formatConversationPreviews(rows);
    final conversationRows = formatted
        .whereType<Map<String, dynamic>>()
        .where((r) => !(r['is_circle'] as bool? ?? false))
        .toList();
    final enrichedRows = await _attachConversationAvatarConfigs(conversationRows);
    return conversationsFromRows(enrichedRows);
  }

  /// Conversation RPCs predate digital avatars. Enrich their peer ids in one
  /// privacy-filtered query instead of changing the RPC return contract. A
  /// secondary profile failure must not make the conversation list unavailable.
  static Future<List<Map<String, dynamic>>> _attachConversationAvatarConfigs(
    List<Map<String, dynamic>> rows,
  ) async {
    final peerIds = rows
        .map((row) => row['peer_id'])
        .whereType<String>()
        .toSet()
        .toList();
    if (peerIds.isEmpty) return rows;
    try {
      final profileRows = await client
          .from('visible_profiles')
          .select('id,avatar_config')
          .filter('id', 'in', peerIds);
      final configs = <String, dynamic>{};
      for (final raw in profileRows) {
        final profile = Map<String, dynamic>.from(raw as Map);
        configs[profile['id'] as String] = profile['avatar_config'];
      }
      return [
        for (final row in rows)
          if (row['peer_id'] is String && configs.containsKey(row['peer_id']))
            {
              ...row,
              'peer_avatar_config': configs[row['peer_id']],
            }
          else
            row,
      ];
    } catch (_) {
      return rows;
    }
  }

  // For backward compatibility. Incoming pending requests have their own
  // section; outgoing pending requests remain visible with their state.
  static Future<List<Conversation>> fetchConversations() async {
    final all = await fetchAllConversations();
    return all
        .where((c) => !c.isIncomingMessageRequest && !c.isHiddenMessageRequest)
        .toList();
  }

  // ===== Conversation list actions (archive / delete for me) =====
  //
  // These are SECURITY DEFINER RPCs that touch only the caller's own
  // `conversation_participants` row, so state never leaks to the other person.
  // "Mark as unread" is intentionally local to the device (ChatListState).

  /// Move a chat into (or out of) the current user's Archived section.
  static Future<void> setConversationArchived(
    String conversationId, {
    required bool archived,
  }) async {
    await client.rpc('set_conversation_archived', params: {
      'p_conversation_id': conversationId,
      'p_archived': archived,
    });
    triggerConversationRefresh();
  }

  /// Soft-delete a chat for the current user only (WhatsApp "delete for me").
  /// The other participant keeps the chat; messages are not destroyed.
  static Future<void> deleteConversationForMe(String conversationId) async {
    await client.rpc('delete_conversation_for_me', params: {
      'p_conversation_id': conversationId,
    });
    triggerConversationRefresh();
  }

  /// Watch conversations with Realtime updates.
  /// Refetches when messages, conversations or conversation_participants
  /// change, on manual triggers, and on a slow 60s fallback poll.
  ///
  /// Shares one upstream subscription per signed-in user across all listeners
  /// (see [_conversationStreamCache]) so the chat list and nav badges don't each
  /// open a duplicate channel/poll.
  static Stream<List<Conversation>> watchConversations() {
    final uid = client.auth.currentUser?.id;
    if (uid == null) {
      // Signed out: nothing to stream. Return an inert stream rather than
      // attaching a user-less channel.
      return const Stream<List<Conversation>>.empty();
    }
    return _watchAllConversations(uid).map((conversations) => conversations
        .where((c) => !c.isIncomingMessageRequest && !c.isHiddenMessageRequest)
        .toList());
  }

  /// Watches one conversation without hiding incoming requests. The open chat
  /// uses this to refresh its composer when another device accepts or declines.
  static Stream<Conversation?> watchConversation(String conversationId) {
    final uid = client.auth.currentUser?.id;
    if (uid == null) return const Stream<Conversation?>.empty();
    return _watchAllConversations(uid).map((conversations) {
      for (final conversation in conversations) {
        if (conversation.id == conversationId) return conversation;
      }
      return null;
    });
  }

  /// Raw shared stream used by both normal chats and the request section.
  /// Keeping one upstream avoids duplicate realtime channels and pollers.
  static Stream<List<Conversation>> _watchAllConversations(String uid) =>
      _conversationStreamCache
          .getOrCreate(uid, _buildConversationsStream)
          .stream;

  /// Builds (but does not cache) the live conversation stream for [uid].
  /// Used as the first listener's upstream; subsequent listeners reuse it.
  static StreamController<List<Conversation>> _buildConversationsStream(
      String uid) {
    final controller = StreamController<List<Conversation>>.broadcast();
    final debouncer = ConversationRealtime();
    StreamSubscription<void>? triggers;
    StreamSubscription<void>? poll;
    RealtimeChannel? channel;
    var listeners = 0;
    var hasFreshConversations = false;

    Future<void> refresh() async {
      if (controller.isClosed) return;
      // This stream belongs to [uid]. Never use the currently signed-in user
      // here: an old realtime callback must not write or emit under a new
      // account after a session switch.
      final cacheUserId = uid;
      try {
        if (client.auth.currentUser?.id != cacheUserId) return;
        final value = await fetchAllConversations();
        if (client.auth.currentUser?.id != cacheUserId) return;
        unawaited(LocalCache.saveConversations(cacheUserId, value));
        hasFreshConversations = true;
        if (!controller.isClosed) controller.add(value);
      } catch (e) {
        final emitted = await CachedReadFallback.emit<Conversation>(
          load: () => LocalCache.loadConversations(cacheUserId),
          onCached: (cached) {
            if (!hasFreshConversations && !controller.isClosed) {
              controller.add(cached);
            }
          },
          isActive: () =>
              !controller.isClosed &&
              client.auth.currentUser?.id == cacheUserId,
        );
        final isActive = !controller.isClosed &&
            client.auth.currentUser?.id == cacheUserId;
        if (!emitted && isActive) controller.addError(e);
      }
    }

    void schedule() => debouncer.schedule(() => unawaited(refresh()));

    controller.onListen = () {
      listeners++;
      if (listeners == 1) {
        triggers = _convRefreshController.stream.listen((_) => schedule());
        unawaited(CachedReadFallback.emit<Conversation>(
          load: () => LocalCache.loadConversations(uid),
          onCached: (cached) {
            if (!hasFreshConversations && !controller.isClosed) {
              controller.add(cached);
            }
          },
          isActive: () =>
              !controller.isClosed && client.auth.currentUser?.id == uid,
        ));
        try {
          RealtimeChannel built = client.channel('bro-conversations-$uid');
          for (final table in const <String>[
            'conversations',
            'conversation_participants',
            'messages',
          ]) {
            built = built.onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: table,
              callback: (_) => schedule(),
            );
          }
          channel = built.subscribe((status, _) {
            if (status != RealtimeSubscribeStatus.subscribed) {
              // Schedule a reconnect so the stream stays alive instead of
              // silently stopping when the channel drops.
              _scheduleConvReconnect();
            } else {
              _convReconnectAttempts = 0;
            }
          });
        } catch (e) {
          dev.log('Conversation Realtime setup failed: $e', error: e);
          _scheduleConvReconnect();
        }
        poll = Stream<void>.periodic(const Duration(seconds: 60))
            .listen((_) => unawaited(refresh()));
      }
      unawaited(refresh());
    };

    controller.onCancel = () {
      listeners--;
      if (listeners > 0) return;
      listeners = 0;
      // Last listener gone: drop the cached controller so the next subscriber
      // gets a fresh upstream (and the channel is fully released).
      _conversationStreamCache.remove(uid);
      debouncer.cancel();
      triggers?.cancel();
      poll?.cancel();
      final active = channel;
      channel = null;
      if (active != null) unawaited(client.removeChannel(active));
    };

    return controller;
  }

  // Messages
  /// Broadcast controllers are scoped by both account and conversation. The
  /// account component prevents a stream from a previous session being reused
  /// after an account switch, even when sign-out was not explicitly called.
  static final _messageStreams = <String, StreamController<List<Message>>>{};
  static final _messageRefreshHandlers = <String, Future<void> Function()>{};

  static String _messageStreamKey(String userId, String conversationId) =>
      '$userId|$conversationId';

  /// Shared per-user conversation streams.
  ///
  /// The conversation list and the navigation badges each subscribe to the
  /// conversations. Previously each call opened its *own* Realtime channel,
  /// 60s poll and full refetch stream, so a chat list + home nav mounted
  /// together ran the entire realtime/polling pipeline twice for the same
  /// data. Caching one broadcast controller per user (ref-counted on
  /// listen/cancel) makes all subscribers share a single upstream
  /// subscription. Teardown mirrors [watchMessages] (see
  /// [_messageStreams]) and the cache is cleared on sign-out.
  static final _conversationStreamCache =
      KeyedStreamCache<String, StreamController<List<Conversation>>>(
    build: _buildConversationsStream,
  );

  /// Last raw rows (id + updated_at) and last emitted list per conversation,
  /// used to skip redundant enrichment/re-emission. Realtime can deliver the
  /// same logical state more than once (e.g. a read-receipt refetch that does
  /// not change any message); re-emitting an identical list forces the whole
  /// chat screen to rebuild for no visible change.
  static final _messageLastRows =
      <String, List<Map<String, dynamic>>>{};

  /// Force an immediate refetch of an active conversation stream. Used when
  /// connectivity returns so missed messages arrive even if Realtime dropped.
  static Future<void> refreshMessages(String conversationId) async {
    final userId = client.auth.currentUser?.id;
    if (userId == null) return;
    final handler =
        _messageRefreshHandlers[_messageStreamKey(userId, conversationId)];
    if (handler == null) return;
    await handler();
  }

  /// Refreshes every message stream currently owned by the active account.
  /// This lets the app-level reconnect coordinator update open chats even when
  /// their individual screens are not initiating a retry.
  static Future<void> refreshActiveMessages() async {
    final userId = client.auth.currentUser?.id;
    if (userId == null) return;
    final prefix = '$userId|';
    final handlers = _messageRefreshHandlers.entries
        .where((entry) => entry.key.startsWith(prefix))
        .map((entry) => entry.value)
        .toList();
    await Future.wait(handlers.map((handler) => handler()));
  }

  static Stream<List<Message>> watchMessages(String conversationId) {
    final userId = client.auth.currentUser?.id;
    if (userId == null) return const Stream<List<Message>>.empty();
    final String accountId = userId;
    final key = _messageStreamKey(accountId, conversationId);
    final controller = _messageStreams.putIfAbsent(key, () {
      final controller = StreamController<List<Message>>.broadcast();
      _initMessageController(
        controller,
        conversationId,
        userId: accountId,
        streamKey: key,
      );
      return controller;
    });
    return controller.stream;
  }

  /// Initializes a [controller] for [conversationId] with Supabase stream
  /// subscriptions. Called once per account/conversation pair.
  static void _initMessageController(
    StreamController<List<Message>> controller,
    String conversationId, {
    required String userId,
    required String streamKey,
  }) {
    var hasFreshMessages = false;
    Future<bool> emitCached() => CachedReadFallback.emit<Message>(
          load: () => LocalCache.loadMessages(userId, conversationId),
          onCached: (cached) {
            if (!hasFreshMessages && !controller.isClosed) {
              controller.add(cached);
            }
          },
          isActive: () =>
              !controller.isClosed && client.auth.currentUser?.id == userId,
        );

    Future<void> enrichAndEmit(
      List<Map<String, dynamic>> rows, {
      String? cacheUserId,
      bool allowDedupe = true,
    }) async {
      if (controller.isClosed) return;
      if (cacheUserId != null && client.auth.currentUser?.id != cacheUserId) {
        return;
      }
      try {
        if (allowDedupe) {
          final lastRows = _messageLastRows[streamKey];
          if (lastRows != null && messagesRowsEqual(lastRows, rows)) {
            // Same rows as last time: nothing to re-enrich or re-emit. This is
            // the common case when a subscription re-delivers a stable window.
            return;
          }
        }
        final messageIds = rows.map((r) => r['id'] as String).toList();
        final readByPeerSet = <String>{};
        final reactionsMap = <String, List<Map<String, dynamic>>>{};
        final hiddenIds = <String>{};
        if (messageIds.isNotEmpty && currentUser != null) {
          final me = currentUser!;
          try {
            final reads = await client
                .from('message_reads')
                .select('message_id')
                .filter('message_id', 'in', messageIds)
                .neq('user_id', me.id);
            for (final row in reads as List) {
              readByPeerSet.add(row['message_id'] as String);
            }
            // Fetch reactions for all messages in batch
            final reactions = await client
                .from('message_reactions')
                .select('message_id,emoji,user_id,created_at')
                .filter('message_id', 'in', messageIds);
            for (final row in reactions as List) {
              final mid = row['message_id'] as String;
              reactionsMap.putIfAbsent(mid, () => []).add(row);
            }
            final hides = await client
                .from('message_hides')
                .select('message_id')
                .eq('user_id', me.id)
                .filter('message_id', 'in', messageIds);
            for (final row in hides as List) {
              hiddenIds.add(row['message_id'] as String);
            }
          } catch (e) {
            _logUnexpected('watchMessages enrichment', e);
          }
        }

        final now = DateTime.now();
        final visible = rows
            .where((r) =>
                !hiddenIds.contains(r['id'] as String) &&
                (r['expires_at'] == null ||
                    DateTime.parse(r['expires_at'] as String).isAfter(now)))
            .toList(growable: false);
        final enriched = [
          for (final row in visible)
            _messageFromRow(
              row,
              messageContentForThread(
                row['content'] as String,
                row['content_format'] is String
                    ? row['content_format'] as String
                    : null,
                forwarded: row['forward_from_id'] != null,
              ),
              readByPeerSet,
              reactionsMap,
            )
        ];
        if (cacheUserId != null && client.auth.currentUser?.id == cacheUserId) {
          unawaited(
              LocalCache.saveMessages(cacheUserId, conversationId, enriched));
        }
        // Enrichment performs several awaits; the session may have changed
        // while those requests were in flight.
        if (cacheUserId != null && client.auth.currentUser?.id != cacheUserId) {
          return;
        }
        hasFreshMessages = true;
        if (!controller.isClosed) controller.add(enriched);
        if (allowDedupe) {
          _messageLastRows[streamKey] = rows;
        }
      } catch (e) {
        final emitted = cacheUserId != null ? await emitCached() : false;
        final isActive = !controller.isClosed &&
            (cacheUserId == null ||
                client.auth.currentUser?.id == cacheUserId);
        if (!emitted && isActive) controller.addError(e);
      }
    }

    Future<void> fetchAndEmit({bool force = true}) async {
      if (client.auth.currentUser?.id != userId) return;
      try {
        final rows = await client
            .from('messages')
            .select()
            .eq('conversation_id', conversationId)
            .order('created_at', ascending: true);
        await enrichAndEmit(rows,
            cacheUserId: userId, allowDedupe: !force);
      } catch (e) {
        final emitted = await emitCached();
        final isActive = !controller.isClosed &&
            client.auth.currentUser?.id == userId;
        if (!emitted && isActive) controller.addError(e);
      }
    }

    StreamSubscription? messagesSub;
    StreamSubscription? readsSub;
    var listeners = 0;
    /// Collapses bursts of read receipts (e.g. a scroll that marks many
    /// messages read at once) into a single refetch instead of one per row.
    Timer? readDebounce;

    controller.onListen = () {
      listeners++;
      _messageRefreshHandlers[streamKey] = fetchAndEmit;
      if (listeners == 1) {
        hasFreshMessages = false;
        final messagesStream = client
            .from('messages')
            .stream(primaryKey: ['id'])
            .eq('conversation_id', conversationId)
            .order('created_at', ascending: true)
            .asBroadcastStream();
        // Read receipts are global to the account; re-fetch this thread when one arrives.
        final readsStream = client
            .from('message_reads')
            .stream(primaryKey: ['message_id', 'user_id'])
            .asBroadcastStream();
        unawaited(emitCached());
        // Initial load + messages stream
        messagesSub = messagesStream.listen(
          (rows) => enrichAndEmit(
            rows,
            cacheUserId: userId,
          ),
          onError: (e) async {
            final emitted = await emitCached();
            final isActive = !controller.isClosed &&
                client.auth.currentUser?.id == userId;
            if (!emitted && isActive) controller.addError(e);
          },
        );
        // Re-enrich when any read receipt changes (triggers re-fetch of messages)
        readsSub = readsStream.listen((_) {
          // Reads can arrive in bursts (bulk read on open/scroll). Debounce so a
          // burst produces one refetch, not one per receipt. The refetch forces
          // a fresh read-state rebuild (allowDedupe:false) so read ticks stay
          // correct.
          readDebounce?.cancel();
          readDebounce = Timer(const Duration(milliseconds: 250), () {
            readDebounce = null;
            unawaited(fetchAndEmit());
          });
        }, onError: (Object error) => _logUnexpected('watchMessages read receipts', error));
        // Also do an initial enrich in case stream hasn't emitted yet
        unawaited(fetchAndEmit());
      }
    };

    controller.onCancel = () {
      listeners--;
      if (listeners == 0) {
        _messageRefreshHandlers.remove(streamKey);
        unawaited(messagesSub?.cancel());
        unawaited(readsSub?.cancel());
        messagesSub = null;
        readsSub = null;
        readDebounce?.cancel();
        readDebounce = null;
      }
    };
  }

  static Message _messageFromRow(
    Map<String, dynamic> r,
    String content,
    Set<String> readByPeerSet,
    Map<String, List<Map<String, dynamic>>> reactionsMap,
  ) {
    final id = r['id'] as String;
    final msg = Message.fromJson(r);
    return Message(
      id: msg.id,
      conversationId: msg.conversationId,
      senderId: msg.senderId,
      content: content,
      contentFormat: msg.contentFormat,
      createdAt: msg.createdAt,
      readAt: msg.readAt,
      expiresAt: msg.expiresAt,
      pinnedAt: msg.pinnedAt,
      editedAt: msg.editedAt,
      originalContent: msg.originalContent,
      readByPeer: readByPeerSet.contains(id) || msg.readAt != null,
      replyToId: msg.replyToId,
      forwardFromId: msg.forwardFromId,
      reactions: reactionsMap[id] ?? [],
    );
  }

  /// Compares two raw row sets by id + updated_at, ignoring ordering/whitespace
  /// noise that does not affect rendering. Used to suppress redundant
  /// re-enrichment when a realtime stream re-delivers an unchanged window.
  /// Compares two raw row sets by id + updated_at/expires_at, ignoring
  /// ordering/whitespace noise that does not affect rendering. Used to suppress
  /// redundant re-enrichment when a realtime stream re-delivers an unchanged
  /// window. Public (rather than private) so it can be regression-tested.
  static bool messagesRowsEqual(
    List<Map<String, dynamic>> a,
    List<Map<String, dynamic>> b,
  ) {
    if (a.length != b.length) return false;
    final mapB = <String, String?>{};
    for (final r in b) {
      mapB[r['id'] as String] = '${r['updated_at'] ?? ''}|${r['expires_at'] ?? ''}';
    }
    for (final r in a) {
      if (mapB[r['id'] as String] !=
          '${r['updated_at'] ?? ''}|${r['expires_at'] ?? ''}') {
        return false;
      }
    }
    return true;
  }

  static Future<Message> sendMessage(String conversationId, String content,
      {Duration? expiry,
      String? replyToId,
      String? expectedSenderId,
      String? messageId}) async {
    return sendMessageWithReply(
      conversationId: conversationId,
      content: content,
      replyToId: replyToId,
      expiry: expiry,
      expectedSenderId: expectedSenderId,
      messageId: messageId,
    );
  }

  /// Mark all unread inbound messages in [conversationId] as read.
  /// Inserts read receipts into [message_reads] so the sender can see
  /// the peer has read the messages (blue double-check).
  static Future<void> markRead(String conversationId) async {
    await client.rpc('mark_messages_read', params: {
      'p_conversation_id': conversationId,
    });
  }

  static Future<void> updateMessage(String messageId, String content) async {
    final owner = currentUser?.id;
    final current = await client
        .from('messages')
        .select('content')
        .eq('id', messageId)
        .eq('sender_id', owner!)
        .single();
    if (currentUser?.id != owner) throw StateError('Account changed');
    if (content == current['content']) return;
    await client
        .from('messages')
        .update({
          'content': content,
          'content_format': LegacyMessageCodec.plaintext,
        })
        .eq('id', messageId)
        .eq('sender_id', owner)
        .select('id')
        .single();
    if (currentUser?.id != owner) return;
    await client.from('message_edit_history').insert({
      'message_id': messageId,
      'previous_content': current['content'],
      'new_content': content,
    });
  }

  /// Fetch the edit history for a message.
  static Future<List<Map<String, dynamic>>> fetchEditHistory(
      String messageId) async {
    final result = await client
        .from('message_edit_history')
        .select('previous_content, new_content, edited_at')
        .eq('message_id', messageId)
        .order('edited_at', ascending: true);
    return List<Map<String, dynamic>>.from(result as List);
  }

  // The RPC derives the conversation from the message and enforces the
  // five-pin limit and author-only rule server-side.
  static Future<void> setMessagePinned(String messageId, bool pinned) async {
    await client.rpc('pin_message', params: {
      'msg_id': messageId,
      'do_pin': pinned,
    });
  }

  static Future<void> deleteMessage(String messageId) async {
    final me = currentUser;
    if (me == null) return;
    await client.from('message_hides').upsert({
      'message_id': messageId,
      'user_id': me.id,
    }, onConflict: 'message_id,user_id');
    // Trigger conversation list refresh so the chat list updates (last message, etc.)
    triggerConversationRefresh();
  }

  static Future<void> deleteMessageForEveryone(String messageId) async {
    final me = currentUser;
    if (me == null) return;
    // Check if within time window (e.g., 1 hour) and verify sender
    final message = await client
        .from('messages')
        .select('created_at, sender_id, conversation_id')
        .eq('id', messageId)
        .single();
    final senderId = message['sender_id'] as String;
    final conversationId = message['conversation_id'] as String;

    // Verify the current user is the sender AND is a participant in the conversation
    // This prevents admin impersonation via conversation type confusion
    final isParticipant = await client
        .from('conversation_participants')
        .select('user_id')
        .eq('conversation_id', conversationId)
        .eq('user_id', me.id)
        .maybeSingle();

    if (isParticipant == null) {
      throw StateError('Not a participant in this conversation');
    }

    // Only the original sender can delete for everyone
    if (senderId != me.id) {
      throw StateError('Only the message sender can delete for everyone');
    }

    final createdAt = DateTime.parse(message['created_at'] as String);
    final now = DateTime.now().toUtc();
    final diff = now.difference(createdAt);

    // Get message content before deletion to clean up any attachment
    final content = message['content'] as String;

    if (diff > const Duration(hours: 1)) {
      // Soft delete - replace content with "This message was deleted"
      await client
          .from('messages')
          .update({
            'content': 'This message was deleted',
            'edited_at': now.toIso8601String(),
          })
          .eq('id', messageId)
          .eq('sender_id', senderId);
      // Clean up attachment if it was an attachment message
      if (content.startsWith('attachment:')) {
        await _cleanupAttachmentFromContent(content);
      }
    } else {
      // Hard delete within 1 hour
      await client
          .from('messages')
          .delete()
          .eq('id', messageId)
          .eq('sender_id', senderId);
      // Clean up attachment if it was an attachment message
      if (content.startsWith('attachment:')) {
        await _cleanupAttachmentFromContent(content);
      }
    }
  }

  static Future<void> setMessageExpiry(
      String conversationId, Duration? expiry) async {
    // Client-side validation before sending
    if (expiry != null && expiry != Duration.zero) {
      const minExpiry = Duration(minutes: 1);
      const maxExpiry = Duration(days: 365);
      if (expiry < minExpiry || expiry > maxExpiry) {
        throw ArgumentError(
            'Message expiry must be between 1 minute and 365 days');
      }
    }

    await client.rpc('set_conversation_message_expiry', params: {
      'p_conversation_id': conversationId,
      'p_message_expiry': expiry == null || expiry == Duration.zero
          ? '0 seconds'
          : '${expiry.inSeconds} seconds',
    });
  }

  static Future<Duration?> getMessageExpiry(String conversationId) async {
    try {
      final row = await client
          .from('conversations')
          .select('message_expiry')
          .eq('id', conversationId)
          .single();
      final interval = row['message_expiry'] as String?;
      if (interval == null || interval.isEmpty) return null;

      final duration = parseInterval(interval);
      if (duration == null) return null;

      // Defense in depth: clamp to reasonable bounds even if DB has bad data
      const minExpiry = Duration(minutes: 1);
      const maxExpiry = Duration(days: 365);
      if (duration < minExpiry) return minExpiry;
      if (duration > maxExpiry) return maxExpiry;
      if (duration.isNegative) return null;

      return duration;
    } catch (_) {
      return null;
    }
  }

  // ===== Drafts =====

  /// Save a draft for the current user in a conversation.
  static Future<void> saveDraft(String conversationId, String text) async {
    final me = currentUser;
    if (me == null) return;
    await client.rpc('set_conversation_draft', params: {
      'p_conversation_id': conversationId,
      'p_draft': text.isEmpty ? null : text,
    });
  }

  /// Load the saved draft for the current user in a conversation.
  static Future<String?> loadDraft(String conversationId) async {
    final me = currentUser;
    if (me == null) return null;
    final row = await client
        .from('conversation_participants')
        .select('draft')
        .eq('conversation_id', conversationId)
        .eq('user_id', me.id)
        .maybeSingle();
    return row?['draft'] as String?;
  }

  /// Clears a cloud draft only if it still matches the message just delivered.
  /// This avoids erasing text typed while an offline message was syncing.
  static Future<void> clearDraftIfMatches(
    String conversationId,
    String text,
  ) async {
    final current = await loadDraft(conversationId);
    if (current != null && current.trim() == text.trim()) {
      await saveDraft(conversationId, '');
    }
  }

  // Realtime typing broadcast on the conversation's private channel.
  // Send over the joined websocket (not HTTP) and pulse while the peer types.
  static const _typingEvent = 'typing';

  static String _typingTopic(String conversationId) => 'typing:$conversationId';
  static final Map<String, RealtimeChannel> _typingChannels = {};

  // Reconnection state for typing channels: the topic stays subscribed with
  // exponential backoff when the socket drops so the typing indicator can
  // recover without hanging after connect/disconnect fl-aps.
  static final Map<String, Timer> _typingReconnectTimers = {};
  static final Map<String, int> _typingReconnectAttempts = {};
  static const int _typingMaxBackoffSeconds = 32;
  static const int _convMaxBackoffSeconds = 32;
  static Timer? _convReconnectTimer;
  static int _convReconnectAttempts = 0;

  static void _scheduleConvReconnect() {
    final attempts = _convReconnectAttempts++;
    final delaySeconds = 1 << attempts.clamp(0, 5); // 1,2,4,8,16,32...
    final delay =
        Duration(seconds: delaySeconds.clamp(1, _convMaxBackoffSeconds));
    _convReconnectTimer?.cancel();
    _convReconnectTimer = Timer(delay, () {
      _convReconnectTimer = null;
      // Trigger a refresh which will re-establish the channel
      triggerConversationRefresh();
    });
  }

  static void _scheduleTypingReconnect(
    String conversationId,
    void Function(String, bool) onTyping,
  ) {
    final attempts = _typingReconnectAttempts[conversationId] ?? 0;
    _typingReconnectAttempts[conversationId] = attempts + 1;
    final delaySeconds = 1 << attempts.clamp(0, 5); // 1,2,4,8,16,32...
    final delay =
        Duration(seconds: delaySeconds.clamp(1, _typingMaxBackoffSeconds));
    final previous = _typingReconnectTimers.remove(conversationId);
    previous?.cancel();
    _typingReconnectTimers[conversationId] = Timer(delay, () {
      _typingReconnectTimers.remove(conversationId);
      _subscribeTypingChannel(conversationId, onTyping, resetBackoff: false);
    });
  }

  static void _subscribeTypingChannel(
    String conversationId,
    void Function(String userId, bool isTyping) onTyping, {
    bool resetBackoff = true,
  }) {
    final previous = _typingChannels.remove(conversationId);
    if (previous != null) {
      try {
        client.removeChannel(previous);
      } catch (_) {}
    }

    final channel = client.channel(_typingTopic(conversationId),
        opts: const RealtimeChannelConfig(private: true));
    _typingChannels[conversationId] = channel;
    channel.onBroadcast(
      event: _typingEvent,
      callback: (payload) {
        final uid = payload['user_id'] as String?;
        final typing = payload['is_typing'] as bool? ?? false;
        if (uid != null) onTyping(uid, typing);
      },
    );
    channel.subscribe((status, __) {
      // A healthy subscribe resets the backoff counter; any other terminal
      // status (channelError / timedOut / closed) schedules a retry with
      // exponential backoff so the typing indicator self-heals after reconnect.
      if (status == RealtimeSubscribeStatus.subscribed) {
        if (resetBackoff) _typingReconnectAttempts[conversationId] = 0;
      } else if (status != RealtimeSubscribeStatus.subscribed) {
        _scheduleTypingReconnect(conversationId, onTyping);
      }
    });
  }

  /// Verify the current user is a participant in the conversation.
  /// Returns false if not authenticated or not a participant.
  static Future<bool> _verifyConversationParticipant(
      String conversationId) async {
    final me = currentUser?.id;
    if (me == null) return false;

    try {
      final result = await client
          .from('conversation_participants')
          .select('user_id')
          .eq('conversation_id', conversationId)
          .eq('user_id', me)
          .maybeSingle();
      return result != null;
    } catch (_) {
      return false;
    }
  }

  static Future<void> broadcastTyping(
      String conversationId, bool isTyping) async {
    // Verify current user is a participant before broadcasting
    final me = currentUser;
    if (me == null) return;
    final isParticipant = await _verifyConversationParticipant(conversationId);
    if (!isParticipant) return; // Silently ignore - don't leak info

    final channel = _typingChannels[conversationId];
    if (channel == null) return;
    final payload = <String, dynamic>{
      'user_id': me.id,
      'is_typing': isTyping,
    };
    try {
      await channel.sendBroadcastMessage(event: _typingEvent, payload: payload);
    } catch (_) {
      try {
        await channel.httpSend(event: _typingEvent, payload: payload);
      } catch (_) {}
    }
  }

  /// Subscribe to typing broadcasts for a conversation.
  /// Verifies participation before subscribing.
  static void onTyping(String conversationId,
      void Function(String userId, bool isTyping) onTyping) {
    // Verify participation asynchronously, then subscribe
    _verifyConversationParticipant(conversationId).then((allowed) {
      if (!allowed) return;
      // Ensure any existing stale channel is cleaned up before subscribing
      final existing = _typingChannels[conversationId];
      if (existing != null) {
        try {
          client.removeChannel(existing);
        } catch (_) {}
        _typingChannels.remove(conversationId);
      }
      _subscribeTypingChannel(conversationId, onTyping);
    });
  }

  static void unsubscribeTyping(String conversationId) {
    final channel = _typingChannels.remove(conversationId);
    if (channel != null) client.removeChannel(channel);
    // Clear pending reconnects so a stale retry cannot resubscribe after
    // the caller intentionally unsubscribed.
    final timer = _typingReconnectTimers.remove(conversationId);
    timer?.cancel();
    _typingReconnectAttempts.remove(conversationId);
  }

  // ===== Reactions (delegated) =====

  static Future<void> addReaction(String messageId, String emoji) =>
      reactions.Reactions.add(messageId, emoji);

  static Future<void> removeReaction(String messageId, String emoji) =>
      reactions.Reactions.remove(messageId, emoji);

  static Future<List<Map<String, dynamic>>> getReactions(String messageId) =>
      reactions.Reactions.getAll(messageId);

  static Stream<List<Map<String, dynamic>>> watchReactions(String messageId) =>
      reactions.Reactions.watch(messageId);

  // ===== Reply-to (delegated) =====

  static String? validateMessageContent(String content) =>
      message_safety.MessageSafety.validateContent(content);

  // ===== Polls =====

  /// Create a poll message. Returns the created message id.
  static Future<String> createPoll({
    required String conversationId,
    required String question,
    required List<String> options,
    bool allowsMultiple = false,
    DateTime? expiresAt,
    String? replyToId,
  }) async {
    final result = await client.rpc('create_poll', params: {
      'p_conversation_id': conversationId,
      'p_question': question,
      'p_options': options,
      'p_allows_multiple': allowsMultiple,
      'p_expires_at': expiresAt?.toIso8601String(),
      if (replyToId != null) 'p_reply_to_id': replyToId,
    });
    final messageId = result is String ? result : null;
    if (messageId == null || messageId.isEmpty) {
      throw StateError('Poll creation failed: no message id returned.');
    }
    return messageId;
  }

  /// Cast (+p_add=true) or remove (-p_add=false) a vote on an option.
  static Future<void> votePoll({
    required String pollId,
    required String optionId,
    bool add = true,
  }) async {
    await client.rpc('vote_poll', params: {
      'p_poll_id': pollId,
      'p_option_id': optionId,
      'p_add': add,
    });
  }

  /// Fetch a poll with option counts for display in the bubble.
  static Future<Poll> getPollResults(String pollId) async {
    final raw =
        await client.rpc('get_poll_results', params: {'p_poll_id': pollId});
    return parsePollResults(raw);
  }

  /// Resolve legacy poll messages, whose content snapshot may not contain the
  /// poll id, through the participant-readable polls table.
  static Future<Poll> getPollResultsForMessage(String messageId) async {
    final row = await client
        .from('polls')
        .select('id')
        .eq('message_id', messageId)
        .maybeSingle();
    final pollId = row?['id'];
    if (pollId is! String || pollId.isEmpty) {
      throw StateError('Poll not found.');
    }
    return getPollResults(pollId);
  }

  @visibleForTesting
  static Poll parsePollResults(Object? raw) {
    final decoded = switch (raw) {
      Map value => Map<String, dynamic>.from(value),
      String value => Map<String, dynamic>.from(jsonDecode(value) as Map),
      _ => throw StateError('Unexpected poll result shape.'),
    };
    return Poll.fromJson(decoded);
  }

  // ===== In-chat message search =====

  /// Full-text search within a conversation. Returns messages with a
  /// highlighted snippet. The result rows use the same shape as [Message]
  /// plus a `snippet` field.
  static Future<List<Map<String, dynamic>>> searchMessages({
    required String conversationId,
    required String query,
    int limit = 50,
    int offset = 0,
  }) async {
    final result = await client.rpc('search_messages', params: {
      'p_conversation_id': conversationId,
      'p_query': query,
      'p_limit': limit,
      'p_offset': offset,
    });
    if (result is! List) return [];
    return List<Map<String, dynamic>>.from(result);
  }

  /// Smart search across every conversation the current user participates in.
  ///
  /// Combines the full-text index with trigram similarity and substring
  /// matching, so typos still find the message. Requires the
  /// `search_all_messages` RPC migration.
  static Future<List<Map<String, dynamic>>> searchAllMessages({
    required String query,
    int limit = 30,
    int offset = 0,
  }) async {
    final result = await client.rpc('search_all_messages', params: {
      'p_query': query,
      'p_limit': limit,
      'p_offset': offset,
    });
    if (result is! List) return [];
    return List<Map<String, dynamic>>.from(result);
  }

  // ===== Forward messages =====

  /// Forward a message to another conversation. Returns the new message id.
  static Future<String> forwardMessage({
    required String messageId,
    required String targetConversationId,
  }) async {
    final result = await client.rpc('forward_message', params: {
      'p_message_id': messageId,
      'p_target_conversation_id': targetConversationId,
    });
    final messageIdResult = result is String ? result : null;
    if (messageIdResult == null || messageIdResult.isEmpty) {
      throw StateError('Forward failed: no message id returned.');
    }
    return messageIdResult;
  }

  static Future<Message> sendMessageWithReply({
    required String conversationId,
    required String content,
    String? replyToId,
    Duration? expiry,
    String? expectedSenderId,
    String? messageId,
  }) async {
    final owner = currentUser?.id;
    if (owner == null ||
        (expectedSenderId != null && expectedSenderId != owner)) {
      throw StateError('The sender is no longer signed in.');
    }
    final effectiveMessageId = messageId ?? const Uuid().v4();
    return message_safety.MessageSafety.send(
      conversationId: conversationId,
      content: content,
      messageId: effectiveMessageId,
      validationContent: content,
      contentFormat: LegacyMessageCodec.plaintext,
      replyToId: replyToId,
      expiry: expiry,
      expectedSenderId: owner,
    );
  }

  static Future<Message?> getReplyPreview(String messageId) async {
    final message =
        await message_safety.MessageSafety.getReplyPreview(messageId);
    if (message == null) return null;
    return Message(
      id: message.id,
      conversationId: message.conversationId,
      senderId: message.senderId,
      content: messageContentForThread(
        message.content,
        message.contentFormat,
        forwarded: message.forwardFromId != null,
      ),
      contentFormat: message.contentFormat,
      createdAt: message.createdAt,
      forwardFromId: message.forwardFromId,
    );
  }

  // ===== Read Receipts (delegated) =====

  static Future<bool> getReadReceiptsEnabled() =>
      read_receipts.ReadReceipts.isEnabled();

  static Future<void> setReadReceiptsEnabled(bool enabled) =>
      read_receipts.ReadReceipts.setEnabled(enabled);

  // ===== Block/Report (delegated) =====

  static Future<void> blockUser(String userId) =>
      block_report.BlockReport.block(userId);

  static Future<void> unblockUser(String userId) =>
      block_report.BlockReport.unblock(userId);

  static Future<bool> isUserBlocked(String userId) =>
      block_report.BlockReport.isBlocked(userId);

  static Future<List<String>> getBlockedUserIds() =>
      block_report.BlockReport.blockedIds();

  static Future<void> reportUser({
    required String userId,
    required String reason,
    String? details,
  }) =>
      block_report.BlockReport.report(
        userId: userId,
        reason: reason,
        details: details,
      );

  // ===== Conversation Peer Lookup =====

  /// Look up the peer user ID for a 1:1 conversation.
  static Future<String?> getPeerUserId(String conversationId) async {
    try {
      final me = currentUser?.id;
      if (me == null) return null;
      final res = await client
          .from('conversation_participants')
          .select('user_id')
          .eq('conversation_id', conversationId)
          .neq('user_id', me);
      if ((res as List).isEmpty) return null;
      return res.first['user_id'] as String;
    } catch (_) {
      return null;
    }
  }

  /// Notifier for chat background changes.
  /// Listen to this to refresh the chat background when settings change.
  static final chatBackgroundChanged = ValueNotifier<int>(0);

  /// Call this after updating the chat background to notify listeners.
  static void notifyChatBackgroundChanged() {
    chatBackgroundChanged.value++;
  }
}
