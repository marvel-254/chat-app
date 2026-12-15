import 'package:flutter/foundation.dart';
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
import '../models/music_track.dart';
import '../models/profile_theme.dart';
import 'avatar_upload.dart';
import '../models/avatar_config.dart';
import '../models/mini_app.dart';
import 'search_safety.dart';
import 'conversation_realtime.dart';
import 'reactions.dart' as reactions;
import 'message_safety.dart' as message_safety;
import 'read_receipts.dart' as read_receipts;
import 'block_report.dart' as block_report;
import 'legacy_message_codec.dart';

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

  static Future<void> signOut() {
    passwordRecoveryPending.value = false;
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

  static Future<String> uploadAnimatedAvatar(
      Uint8List bytes, String filename) async {
    if (bytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('Animated avatars must be 5 MB or smaller.');
    }
    final extension = path.extension(filename).toLowerCase();
    if (extension != '.gif') {
      throw ArgumentError('Animated avatars must be GIF files.');
    }
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    const objectPathSuffix = '/animated-avatar.gif';
    final objectPath = '${me.id}$objectPathSuffix';
    await client.storage.from('profile-media').uploadBinary(
          objectPath,
          bytes,
          fileOptions: const FileOptions(
            upsert: true,
            cacheControl: '3600',
            contentType: 'image/gif',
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
    if (follow) {
      final target = await _fetchProfile(userId);
      final private = target?.isPrivate ?? false;
      if (private) {
        // Private account: create a pending follow request.
        await client.from('follow_requests').upsert(
            {'requester_id': me.id, 'target_id': userId},
            onConflict: 'requester_id,target_id', ignoreDuplicates: true);
      } else {
        // Public account: direct follow.
        await client.from('user_follows').upsert(
            {'follower_id': me.id, 'followed_id': userId},
            onConflict: 'follower_id,followed_id', ignoreDuplicates: true);
      }
    } else {
      // Unfollow: remove any pending request AND any approved edge.
      await client
          .from('follow_requests')
          .delete()
          .eq('requester_id', me.id)
          .eq('target_id', userId);
      await client
          .from('user_follows')
          .delete()
          .eq('follower_id', me.id)
          .eq('followed_id', userId);
    }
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
    await client.rpc('cancel_follow_request', params: {'p_target_id': targetId});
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
  }) async {
    try {
      final rows = await client.rpc('get_incoming_follow_requests', params: {
        'p_limit': (limit ?? 30).clamp(1, 100).toInt(),
        'p_offset': (offset ?? 0).clamp(0, 100000).toInt(),
      });
      return Ok((rows as List).cast<Map<String, dynamic>>());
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
  }) async {
    try {
      final rows = await client.rpc('get_outgoing_follow_requests', params: {
        'p_limit': (limit ?? 30).clamp(1, 100).toInt(),
        'p_offset': (offset ?? 0).clamp(0, 100000).toInt(),
      });
      return Ok((rows as List).cast<Map<String, dynamic>>());
    } catch (e) {
      _logUnexpected('getOutgoingFollowRequests', e);
      return Err(e);
    }
  }

  static Future<Profile?> _fetchProfile(String userId) async {
    try {
      final row = await client
          .from('profiles')
          .select('*')
          .eq('id', userId)
          .maybeSingle();
      if (row == null) return null;
      return Profile.fromJson(row);
    } catch (_) {
      return null;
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

  static Future<Result<List<Profile>>> _connections(String userId, String direction,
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
      'privacy': privacy,
    };
    final description = imageDescription?.trim();
    if (description != null && description.isNotEmpty) {
      payload['image_description'] = description;
      try {
        await client.from('statuses').insert(payload);
        return;
      } catch (_) {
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
            final userIds =
                activeRows.map((r) => r['user_id'] as String).toSet().toList();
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
      Uint8List bytes, String filename) async {
    // Photos: 5 MB; Video: 20 MB; Audio: 5 MB.
    final maxBytes = filename.toLowerCase().endsWith('.mp4')
        ? 20 * 1024 * 1024
        : (filename.toLowerCase().endsWith('.webm')
            ? 5 * 1024 * 1024
            : 5 * 1024 * 1024);
    if (bytes.length > maxBytes) {
      throw ArgumentError(
          filename.toLowerCase().endsWith('.mp4')
              ? 'Status videos must be 20 MB or smaller.'
              : 'Status audio must be 5 MB or smaller.');
    }
    final me = currentUser;
    if (me == null) throw StateError('Not authenticated');
    final uid = me.id;
    final extension = path.extension(filename).toLowerCase();
    final safeExt = switch (extension) {
      '.png' => '.png',
      '.webp' => '.webp',
      '.gif' => '.gif',
      '.mp4' => '.mp4',
      '.webm' => '.webm',
      _ => '.jpg',
    };
    final contentType = switch (safeExt) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      '.mp4' => 'video/mp4',
      '.webm' => 'audio/webm',
      _ => 'image/jpeg',
    };
    // Status media lives in a private bucket (#169); access goes through
    // signed URLs so only the owner and authorized viewers can read it.
    final objectPath = '$uid/${const Uuid().v4()}$safeExt';
    await client.storage.from('status-media').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            upsert: false,
            cacheControl: '3600',
            contentType: contentType,
          ),
        );
    return objectPath;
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

  /// Download a GIF from a URL and upload it to storage as an attachment.
  static Future<Map<String, dynamic>> uploadAttachmentFromUrl(
      String conversationId, String url, String extension) async {
    final owner = currentUser?.id;
    final response = await http.get(Uri.parse(url));
    if (currentUser?.id != owner) throw StateError('Account changed');
    if (response.statusCode != 200) {
      throw Exception('Failed to download attachment: ${response.statusCode}');
    }
    final filename = 'download.$extension';
    return uploadAttachment(
        conversationId, response.bodyBytes, filename, 'image/$extension');
  }

  // Conversations
  static Future<List<dynamic>> fetchConversationsWithCircles() async {
    try {
      final dynamic result = await client.rpc('get_all_conversations_for_user');
      if (result is List) return formatConversationPreviews(result);
      return [];
    } on PostgrestException catch (e) {
      // Fallback: the circles-enhanced RPC may not exist on production yet.
      // PGRST202 = function not found.
      final msg = e.message.toLowerCase();
      if (msg.contains('not found') || msg.contains('pgrst202')) {
        debugPrint(
            'get_all_conversations_for_user RPC not found, falling back to get_conversations_for_user');
        Sentry.captureException(
          Exception(
              'RPC get_all_conversations_for_user not found: ${e.message}'),
        );
        try {
          final fallback = await client.rpc('get_conversations_for_user');
          if (fallback is List) return formatConversationPreviews(fallback);
          return [];
        } catch (fb) {
          debugPrint('Fallback RPC also failed: $fb');
          Sentry.captureException(Exception(
              'Fallback RPC get_conversations_for_user also failed: $fb'));
          return [];
        }
      }
      rethrow;
    } catch (e) {
      debugPrint('fetchConversationsWithCircles failed: $e');
      Sentry.captureException(
          Exception('fetchConversationsWithCircles failed: $e'));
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
        id: convId, createdAt: DateTime.now(), updatedAt: DateTime.now());
  }

  // Message Requests — "contacts" means we already share a conversation.
  // There is no `contacts` table; privacy uses shares_conversation() the same way.
  static Future<bool> areContacts(String userId1, String userId2) async {
    if (userId1 == userId2) return true;
    try {
      final mine = await client
          .from('conversation_participants')
          .select('conversation_id')
          .eq('user_id', userId1);
      final ids = (mine as List)
          .map((row) => row['conversation_id'] as String)
          .toList();
      if (ids.isEmpty) return false;
      final theirs = await client
          .from('conversation_participants')
          .select('conversation_id')
          .eq('user_id', userId2)
          .inFilter('conversation_id', ids)
          .limit(1);
      return (theirs as List).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<void> addContact(String contactId) async {
    // Accepting a request already shares a conversation row; nothing to upsert.
    // contactId is kept so callers (acceptMessageRequest) stay unchanged.
    assert(contactId.isNotEmpty);
  }

  static Future<List<Map<String, dynamic>>> _messageRequests() async {
    final me = currentUser?.id;
    if (me == null) return [];
    final rows = await fetchConversationRows();
    final requests = <Map<String, dynamic>>[];
    for (final r in rows) {
      final peerId = r['peer_id'] as String?;
      if (peerId != null && !await areContacts(me, peerId)) {
        requests.add(r);
      }
    }
    return requests;
  }

  static Stream<List<Map<String, dynamic>>> watchMessageRequests() async* {
    yield await _messageRequests();
    yield* Stream.periodic(const Duration(seconds: 30))
        .asyncMap((_) => _messageRequests());
  }

  static Future<void> acceptMessageRequest(
      String conversationId, String peerId) async {
    await addContact(peerId);
  }

  static Future<void> declineMessageRequest(String conversationId) async {
    final me = currentUser?.id;
    if (me == null) return;
    await client
        .from('conversation_participants')
        .delete()
        .eq('conversation_id', conversationId)
        .eq('user_id', me);
  }

  static Future<List<Map<String, dynamic>>> fetchConversationRows() async {
    final res = await client.rpc('get_conversations_for_user');
    return (res as List).cast<Map<String, dynamic>>();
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
              lastMessage: r['last_message'] as String?,
              lastMessageAt: r['last_message_at'] == null
                  ? null
                  : DateTime.parse(r['last_message_at'] as String),
              unreadCount: (r['unread_count'] as num?)?.toInt() ?? 0,
              isLocked: (r['is_locked'] as bool?) ?? false,
              missedCallCount: (r['missed_call_count'] as num?)?.toInt() ?? 0,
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

  // For backward compatibility
  static Future<List<Conversation>> fetchConversations() async {
    // Parse the union result into separate lists
    final dynamic result = await fetchConversationsWithCircles();
    if (result is List) {
      return sortConversationsByRecent(result
          .whereType<Map<String, dynamic>>()
          .where((r) => !(r['is_circle'] as bool? ?? false))
          .map((r) => Conversation(
                id: r['conversation_id'] as String,
                createdAt: DateTime.parse(r['created_at'] as String),
                updatedAt: DateTime.parse(r['updated_at'] as String),
                peerId: r['peer_id'] as String?,
                peerUsername: r['peer_username'] as String?,
                peerDisplayName: r['peer_display_name'] as String?,
                peerAvatarUrl: r['peer_avatar_url'] as String?,
                lastMessage: r['last_message'] as String?,
                lastMessageAt: r['last_message_at'] == null
                    ? null
                    : DateTime.parse(r['last_message_at'] as String),
                unreadCount: (r['unread_count'] as num?)?.toInt() ?? 0,
                isLocked: (r['is_locked'] as bool?) ?? false,
                missedCallCount: (r['missed_call_count'] as num?)?.toInt() ?? 0,
              ))
          .toList());
    }
    return [];
  }

  /// Watch conversations with Realtime updates.
  /// Refetches when messages, conversations or conversation_participants
  /// change, on manual triggers, and on a slow 60s fallback poll.
  static Stream<List<Conversation>> watchConversations() {
    final controller = StreamController<List<Conversation>>.broadcast();
    final debouncer = ConversationRealtime();
    StreamSubscription<void>? triggers;
    StreamSubscription<void>? poll;
    RealtimeChannel? channel;
    var listeners = 0;

    Future<void> refresh() async {
      if (controller.isClosed) return;
      try {
        final value = await fetchConversations();
        if (!controller.isClosed) controller.add(value);
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    void schedule() => debouncer.schedule(() => unawaited(refresh()));

    controller.onListen = () {
      listeners++;
      if (listeners == 1) {
        triggers = _convRefreshController.stream.listen((_) => schedule());
        final uid = client.auth.currentUser?.id;
        if (uid != null) {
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
      debouncer.cancel();
      triggers?.cancel();
      poll?.cancel();
      final active = channel;
      channel = null;
      if (active != null) unawaited(client.removeChannel(active));
    };

    return controller.stream;
  }

  // Messages
  /// Cache of broadcast controllers per conversation so that repeated
  /// [watchMessages] calls for the same conversation share one underlying
  /// Supabase stream subscription and do not hit "already listened to".
  static final _messageStreams = <String, StreamController<List<Message>>>{};

  static Stream<List<Message>> watchMessages(String conversationId) {
    final controller = _messageStreams.putIfAbsent(
      conversationId,
      () => StreamController<List<Message>>.broadcast(),
    );

    // Initialize the controller's subscriptions on first use
    if (!controller.hasListener) {
      _initMessageController(controller, conversationId);
    }

    return controller.stream;
  }

  /// Initializes a [controller] for [conversationId] with Supabase stream
  /// subscriptions. Called once per conversation.
  static void _initMessageController(
    StreamController<List<Message>> controller,
    String conversationId,
  ) {
    Future<void> enrichAndEmit(List<Map<String, dynamic>> rows) async {
      if (controller.isClosed) return;
      try {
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
              displayContent(
                row['content'] as String,
                row['content_format'] is String
                    ? row['content_format'] as String
                    : null,
              ),
              readByPeerSet,
              reactionsMap,
            )
        ];
        if (!controller.isClosed) controller.add(enriched);
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    // Subscribe to messages table
    final messagesStream = client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: true)
        .asBroadcastStream();

    // Subscribe to message_reads for this conversation (via message_id join)
    // We filter message_reads by message_ids from the conversation.
    // Since we can't join in the stream, we listen to all message_reads
    // and re-enrich when any read receipt for our conversation arrives.
    // This is acceptable because read receipts are low volume.
    final readsStream = client
        .from('message_reads')
        .stream(primaryKey: ['message_id', 'user_id'])
        .map((_) => <Map<String, dynamic>>[]) // placeholder, we re-fetch messages
        .asBroadcastStream();

    StreamSubscription? messagesSub;
    StreamSubscription? readsSub;
    var listeners = 0;

    controller.onListen = () {
      listeners++;
      if (listeners == 1) {
        // Initial load + messages stream
        messagesSub = messagesStream.listen(
          enrichAndEmit,
          onError: (e) {
            if (!controller.isClosed) controller.addError(e);
          },
        );
        // Re-enrich when any read receipt changes (triggers re-fetch of messages)
        readsSub = readsStream.listen((_) {
          // Trigger a re-fetch by getting current messages from the stream's cache
          // We can't easily get the latest rows, so we rely on the messages stream
          // to emit again. But readsStream doesn't give us message rows.
          // Instead, we manually re-query messages when a read receipt arrives.
          client
              .from('messages')
              .select()
              .eq('conversation_id', conversationId)
              .order('created_at', ascending: true)
              .then(enrichAndEmit)
              .catchError((e) {
            if (!controller.isClosed) controller.addError(e);
          });
        });
        // Also do an initial enrich in case stream hasn't emitted yet
        client
            .from('messages')
            .select()
            .eq('conversation_id', conversationId)
            .order('created_at', ascending: true)
            .then(enrichAndEmit)
            .catchError((e) {
          if (!controller.isClosed) controller.addError(e);
        });
      }
    };

    controller.onCancel = () {
      listeners--;
      if (listeners == 0) {
        messagesSub?.cancel();
        readsSub?.cancel();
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
      reactions: reactionsMap[id] ?? [],
    );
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
        throw ArgumentError('Message expiry must be between 1 minute and 365 days');
      }
    }

    await client.from('conversations').update({
      'message_expiry': expiry == null || expiry == Duration.zero
          ? '0 seconds'
          : '${expiry.inSeconds} seconds',
    }).eq('id', conversationId);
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
    // Drafts only update an existing participation row. Inserting a row here
    // is forbidden by RLS and produced recurring 42501 errors in production.
    await client
        .from('conversation_participants')
        .update({'draft': text.isEmpty ? null : text})
        .eq('conversation_id', conversationId)
        .eq('user_id', me.id);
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
    final delay = Duration(seconds: delaySeconds.clamp(1, _convMaxBackoffSeconds));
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
    final delay = Duration(seconds: delaySeconds.clamp(1, _typingMaxBackoffSeconds));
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
    if (raw is! String) throw StateError('Unexpected poll result shape.');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return Poll.fromJson(decoded);
  }

  // ===== Apps & Bots (#241 games, #242 watch parties) =====
  //
  // Every write goes through a SECURITY DEFINER RPC (no direct insert/update
  // policies on the session tables). Reads use dedicated get_* RPCs so the
  // session row is returned with a stable shape. All RPCs require the caller
  // to be a member of the session's conversation (via is_conversation_member).

  static Future<GameSession> createGameSession({
    required String chatId,
    required String gameId,
  }) async {
    final res = await client.rpc('create_game_session', params: {
      'p_chat_id': chatId,
      'p_game_id': gameId,
    });
    return GameSession.fromJson(_miniRequireMap(res));
  }

  static Future<GameSession> joinGameSession(String sessionId) async {
    final res = await client.rpc('join_game_session', params: {'p_session_id': sessionId});
    return GameSession.fromJson(_miniRequireMap(res));
  }

  static Future<GameSession> submitGameTurn(String sessionId, int score) async {
    final res = await client.rpc('submit_game_turn', params: {
      'p_session_id': sessionId,
      'p_score': score,
    });
    return GameSession.fromJson(_miniRequireMap(res));
  }

  static Future<GameSession> finishGameSession(String sessionId, String? winnerId) async {
    final res = await client.rpc('finish_game_session', params: {
      'p_session_id': sessionId,
      'p_winner_id': winnerId,
    });
    return GameSession.fromJson(_miniRequireMap(res));
  }

  static Future<GameSession> getGameSession(String sessionId) async {
    final res = await client.rpc('get_game_session', params: {'p_session_id': sessionId});
    return GameSession.fromJson(_miniRequireMap(res));
  }

  static Future<WatchSession> createWatchSession({
    required String chatId,
    required String mediaId,
    required String title,
    String? thumbnailUrl,
  }) async {
    final res = await client.rpc('create_watch_session', params: {
      'p_chat_id': chatId,
      'p_media_id': mediaId,
      'p_title': title,
      'p_thumbnail': thumbnailUrl,
    });
    return WatchSession.fromJson(_miniRequireMap(res));
  }

  static Future<WatchSession> setWatchPlayback(String sessionId, double position, bool isPlaying) async {
    final res = await client.rpc('set_watch_playback', params: {
      'p_session_id': sessionId,
      'p_position': position,
      'p_is_playing': isPlaying,
    });
    return WatchSession.fromJson(_miniRequireMap(res));
  }

  static Future<WatchSession> getWatchSession(String sessionId) async {
    final res = await client.rpc('get_watch_session', params: {'p_session_id': sessionId});
    return WatchSession.fromJson(_miniRequireMap(res));
  }

  static Map<String, dynamic> _miniRequireMap(dynamic res) {
    if (res is! Map) throw StateError('Expected a session object, got ${res.runtimeType}.');
    return Map<String, dynamic>.from(res);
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
      content: displayContent(message.content, message.contentFormat),
      contentFormat: message.contentFormat,
      createdAt: message.createdAt,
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

  /// Get listening history for a user
  static Future<List<Map<String, dynamic>>> getListeningHistory({
    required String userId,
    int limit = 30,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final rows = await client
        .from('music_history')
        .select('''
          *,
          music_tracks!inner(
            external_track_id,
            title,
            artist_name,
            artwork_url,
            canonical_url,
            duration_seconds,
            provider
          )
        ''')
        .eq('user_id', userId)
        .order('played_at', ascending: false)
        .limit(limit);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  /// Save a track to favorites
  static Future<void> addFavoriteTrack({
    required String userId,
    required String trackId,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    await client.from('music_favorites').upsert(
      {
        'user_id': userId,
        'track_id': trackId,
      },
      onConflict: 'user_id,track_id',
    );
  }

  /// Remove a track from favorites
  static Future<void> removeFavoriteTrack({
    required String userId,
    required String trackId,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    await client
        .from('music_favorites')
        .delete()
        .eq('user_id', userId)
        .eq('track_id', trackId);
  }

  /// Resolve a provider track to its local library row without persisting
  /// signed stream URLs. Returns the internal UUID used by favorites,
  /// playlists and history.
  static Future<String> ensureMusicTrack(MusicTrack track) async {
    if (currentUser == null) throw StateError('Not authenticated');
    final result = await client.rpc('ensure_music_track', params: {
      'p_external_id': track.id,
      'p_title': track.title,
      'p_artist_name': track.artistName,
      'p_artwork_url': track.artworkUrl,
      'p_canonical_url': track.canonicalUrl.isEmpty ? null : track.canonicalUrl,
      'p_duration_seconds':
          track.durationSeconds > 0 ? track.durationSeconds : null,
      'p_provider': track.provider,
    });
    return result as String;
  }

  /// Record a play and the matching music event. Provider metadata is stored
  /// by id only; the signed stream URL is never written to the database.
  static Future<void> recordMusicPlay({
    required String userId,
    required MusicTrack track,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final trackId = await ensureMusicTrack(track);
    await client.from('music_history').insert({
      'user_id': userId,
      'track_id': trackId,
      'played_at': DateTime.now().toUtc().toIso8601String(),
      'listened_seconds': 0,
    });
    await client.from('music_events').insert({
      'user_id': userId,
      'track_id': trackId,
      'event_type': 'play',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Record a share event for a track.
  static Future<void> recordMusicShare(MusicTrack track) async {
    final userId = currentUser?.id;
    if (userId == null) throw StateError('Not authenticated');
    final trackId = await ensureMusicTrack(track);
    await client.from('music_events').insert({
      'user_id': userId,
      'track_id': trackId,
      'event_type': 'share',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Get favorite track IDs for a user
  static Future<Set<String>> getFavoriteTrackIds({
    required String userId,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final rows = await client
        .from('music_favorites')
        .select('track_id')
        .eq('user_id', userId);
    return (rows as List).map((row) => row['track_id'] as String).toSet();
  }

  /// Get favorite tracks with details (limited)
  static Future<List<Map<String, dynamic>>> getFavoriteTracks({
    required String userId,
    int limit = 50,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final rows = await client
        .from('music_favorites')
        .select('''
          *,
          music_tracks!inner(
            external_track_id,
            title,
            artist_name,
            artwork_url,
            canonical_url,
            duration_seconds,
            provider
          )
        ''')
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(limit);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  /// Save a playlist
  static Future<void> savePlaylist({
    required String userId,
    required String name,
    required String description,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    await client.from('music_playlists').insert({
      'user_id': userId,
      'name': name,
      'description': description,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }).select();
  }

  /// Get user's playlists
  static Future<List<Map<String, dynamic>>> getPlaylists({
    required String userId,
    int limit = 50,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final rows = await client
        .from('music_playlists')
        .select()
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(limit);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  /// Add track to playlist
  static Future<void> addTrackToPlaylist({
    required String userId,
    required String playlistId,
    required String trackId,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');

    // Calculate next position to avoid unique constraint collision
    final positionResp = await client
        .from('music_playlist_tracks')
        .select('position')
        .eq('playlist_id', playlistId)
        .order('position', ascending: false)
        .limit(1);
    final nextPosition = (positionResp.isNotEmpty)
        ? ((positionResp[0]['position'] as int) + 1)
        : 0;

    await client.from('music_playlist_tracks').insert({
      'playlist_id': playlistId,
      'track_id': trackId,
      'position': nextPosition,
      'added_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Remove track from playlist
  static Future<void> removeTrackFromPlaylist({
    required String userId,
    required String playlistId,
    required String trackId,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    await client
        .from('music_playlist_tracks')
        .delete()
        .eq('playlist_id', playlistId)
        .eq('track_id', trackId);
  }

  /// Get playlist tracks
  static Future<List<Map<String, dynamic>>> getPlaylistTracks({
    required String userId,
    required String playlistId,
    int limit = 50,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final rows = await client
        .from('music_playlist_tracks')
        .select('''
          *,
          music_tracks!inner(
            external_track_id,
            title,
            artist_name,
            artwork_url,
            canonical_url,
            duration_seconds,
            provider
          )
        ''')
        .eq('playlist_id', playlistId)
        .order('position', ascending: true)
        .limit(limit);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  /// Get user's playlists with track counts
  static Future<List<Map<String, dynamic>>> getPlaylistsWithCounts({
    required String userId,
    int limit = 50,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final rows = await client
        .from('music_playlists')
        .select(''',
        music_playlist_tracks(count)
        ''')
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(limit);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  /// Rename a playlist
  static Future<void> renamePlaylist({
    required String userId,
    required String playlistId,
    required String name,
    required String description,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    await client
        .from('music_playlists')
        .update({'name': name, 'description': description})
        .eq('id', playlistId)
        .eq('user_id', userId);
  }

  /// Delete a playlist
  static Future<void> deletePlaylist({
    required String userId,
    required String playlistId,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    await client
        .from('music_playlist_tracks')
        .delete()
        .eq('playlist_id', playlistId);
    await client
        .from('music_playlists')
        .delete()
        .eq('id', playlistId)
        .eq('user_id', userId);
  }

  /// Reorder playlist tracks
  static Future<void> reorderPlaylistTracks({
    required String userId,
    required String playlistId,
    required List<String> trackIdsInOrder,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    final playlist = await client
        .from('music_playlists')
        .select('id')
        .eq('id', playlistId)
        .eq('user_id', userId)
        .maybeSingle();
    if (playlist == null) {
      throw StateError('Playlist not found or access denied');
    }
    for (int i = 0; i < trackIdsInOrder.length; i++) {
      await client
          .from('music_playlist_tracks')
          .update({'position': i})
          .eq('playlist_id', playlistId)
          .eq('track_id', trackIdsInOrder[i]);
    }
  }

  /// Search for tracks on Audius
  /// Provider search is handled by AudiusService; this facade returns the
  /// empty result shape so callers have a stable Supabase boundary.
  static Future<Map<String, List<Map<String, dynamic>>>>
      searchTracksAndArtists({
    required String userId,
    required String query,
    int limit = 10,
  }) async {
    final me = currentUser;
    if (me == null || me.id != userId) throw StateError('Not authenticated');
    return {
      'tracks': <Map<String, dynamic>>[],
      'artists': <Map<String, dynamic>>[]
    };
  }
}
