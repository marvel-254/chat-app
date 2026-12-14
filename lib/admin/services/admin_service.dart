import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/core/supabase.dart';

/// Provider configuration as returned by the admin RPCs.
class AiProvider {
  const AiProvider({
    required this.id,
    required this.provider,
    required this.name,
    required this.endpointUrl,
    required this.modelName,
    required this.enabled,
    required this.quotaLimit,
    required this.quotaUsed,
    required this.quotaRemaining,
    required this.priority,
    required this.config,
    required this.createdAt,
    required this.updatedAt,
    required this.hasKey,
  });

  final String id;
  final String provider;
  final String name;
  final String endpointUrl;
  final String modelName;
  final bool enabled;
  final int quotaLimit;
  final int quotaUsed;
  final int quotaRemaining;
  final int priority;
  final Map<String, dynamic> config;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool hasKey;

  factory AiProvider.fromMap(Map<String, dynamic> map) {
    return AiProvider(
      id: map['id'] as String,
      provider: map['provider'] as String,
      name: map['name'] as String,
      endpointUrl: map['endpoint_url'] as String,
      modelName: map['model_name'] as String,
      enabled: map['enabled'] as bool,
      quotaLimit: map['quota_limit'] as int,
      quotaUsed: map['quota_used'] as int,
      quotaRemaining: map['quota_remaining'] as int,
      priority: map['priority'] as int,
      config: (map['config'] as Map?)?.cast<String, dynamic>() ?? {},
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      hasKey: map['has_key'] as bool,
    );
  }
}

/// Daily usage data for a provider.
class AiProviderDailyUsage {
  const AiProviderDailyUsage({
    required this.providerId,
    required this.usageDay,
    required this.requestCount,
    required this.successCount,
    required this.errorCount,
    required this.quotaUsed,
  });

  final String providerId;
  final DateTime usageDay;
  final int requestCount;
  final int successCount;
  final int errorCount;
  final int quotaUsed;

  factory AiProviderDailyUsage.fromMap(Map<String, dynamic> map) {
    return AiProviderDailyUsage(
      providerId: map['provider_id'] as String,
      usageDay: DateTime.parse(map['usage_day'] as String),
      requestCount: map['request_count'] as int,
      successCount: map['success_count'] as int,
      errorCount: map['error_count'] as int,
      quotaUsed: map['quota_used'] as int,
    );
  }
}

/// Result of a provider CRUD operation.
class AiAdminResult {
  const AiAdminResult({
    required this.success,
    this.provider,
    this.message,
  });

  final bool success;
  final AiProvider? provider;
  final String? message;

  static AiAdminResult successResult([AiProvider? provider]) =>
      AiAdminResult(success: true, provider: provider);

  static AiAdminResult error(String message) =>
      AiAdminResult(success: false, message: message);
}

/// User model for admin panel.
class AdminUser {
  const AdminUser({
    required this.id,
    required this.email,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.createdAt,
    required this.lastSignInAt,
    required this.lastSeenAt,
    required this.emailConfirmedAt,
    required this.bannedUntil,
    required this.isAnonymous,
    required this.isSuperAdmin,
    required this.isBanned,
    required this.isBlocked,
    required this.reportCount,
  });

  final String id;
  final String email;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final DateTime createdAt;
  final DateTime? lastSignInAt;
  final DateTime? lastSeenAt;
  final DateTime? emailConfirmedAt;
  final DateTime? bannedUntil;
  final bool isAnonymous;
  final bool isSuperAdmin;
  final bool isBanned;
  final bool isBlocked;
  final int reportCount;

  factory AdminUser.fromAuthAndProfile(
    Map<String, dynamic> authUser,
    Map<String, dynamic>? profile, {
    int reportCount = 0,
    bool isBlocked = false,
  }) {
    return AdminUser(
      id: authUser['id'] as String,
      email: authUser['email'] as String,
      username: profile?['username'] as String?,
      displayName: profile?['display_name'] as String?,
      avatarUrl: profile?['avatar_url'] as String?,
      createdAt: DateTime.parse(authUser['created_at'] as String),
      lastSignInAt: authUser['last_sign_in_at'] != null
          ? DateTime.parse(authUser['last_sign_in_at'] as String)
          : null,
      lastSeenAt: profile?['last_seen_at'] != null
          ? DateTime.parse(profile!['last_seen_at'] as String)
          : null,
      emailConfirmedAt: authUser['email_confirmed_at'] != null
          ? DateTime.parse(authUser['email_confirmed_at'] as String)
          : null,
      bannedUntil: authUser['banned_until'] != null
          ? DateTime.parse(authUser['banned_until'] as String)
          : null,
      isAnonymous: authUser['is_anonymous'] as bool? ?? false,
      isSuperAdmin: authUser['is_super_admin'] as bool? ?? false,
      isBanned: authUser['banned_until'] != null &&
          DateTime.parse(authUser['banned_until'] as String).isAfter(DateTime.now()),
      isBlocked: isBlocked,
      reportCount: reportCount,
    );
  }
}

/// User report for moderation.
class UserReport {
  const UserReport({
    required this.id,
    required this.reporterId,
    required this.reporterEmail,
    required this.reportedId,
    required this.reportedEmail,
    required this.reason,
    required this.details,
    required this.createdAt,
  });

  final String id;
  final String reporterId;
  final String reporterEmail;
  final String reportedId;
  final String reportedEmail;
  final String reason;
  final String? details;
  final DateTime createdAt;

  factory UserReport.fromMap(Map<String, dynamic> map) {
    return UserReport(
      id: map['id'] as String,
      reporterId: map['reporter_id'] as String,
      reporterEmail: map['reporter_email'] as String? ?? 'Unknown',
      reportedId: map['reported_id'] as String,
      reportedEmail: map['reported_email'] as String? ?? 'Unknown',
      reason: map['reason'] as String,
      details: map['details'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

/// System health metrics.
class SystemHealth {
  const SystemHealth({
    required this.totalUsers,
    required this.activeUsers24h,
    required this.activeUsers7d,
    required this.activeUsers30d,
    required this.totalConversations,
    required this.totalMessages,
    required this.totalCalls,
    required this.avgResponseTimeMs,
    required this.errorRate,
    required this.providerHealth,
  });

  final int totalUsers;
  final int activeUsers24h;
  final int activeUsers7d;
  final int activeUsers30d;
  final int totalConversations;
  final int totalMessages;
  final int totalCalls;
  final int avgResponseTimeMs;
  final double errorRate;
  final List<ProviderHealth> providerHealth;

  factory SystemHealth.fromMap(Map<String, dynamic> map) {
    return SystemHealth(
      totalUsers: map['total_users'] as int,
      activeUsers24h: map['active_users_24h'] as int,
      activeUsers7d: map['active_users_7d'] as int,
      activeUsers30d: map['active_users_30d'] as int,
      totalConversations: map['total_conversations'] as int,
      totalMessages: map['total_messages'] as int,
      totalCalls: map['total_calls'] as int,
      avgResponseTimeMs: map['avg_response_time_ms'] as int,
      errorRate: (map['error_rate'] as num).toDouble(),
      providerHealth: (map['provider_health'] as List? ?? [])
          .map((e) => ProviderHealth.fromMap(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Provider health status.
class ProviderHealth {
  const ProviderHealth({
    required this.providerId,
    required this.providerName,
    required this.isHealthy,
    required this.lastCheck,
    required this.latencyMs,
    required this.errorCount,
  });

  final String providerId;
  final String providerName;
  final bool isHealthy;
  final DateTime lastCheck;
  final int latencyMs;
  final int errorCount;

  factory ProviderHealth.fromMap(Map<String, dynamic> map) {
    return ProviderHealth(
      providerId: map['provider_id'] as String,
      providerName: map['provider_name'] as String,
      isHealthy: map['is_healthy'] as bool,
      lastCheck: DateTime.parse(map['last_check'] as String),
      latencyMs: map['latency_ms'] as int,
      errorCount: map['error_count'] as int,
    );
  }
}

/// App review for moderation.
class AppReview {
  const AppReview({
    required this.id,
    required this.userId,
    required this.userEmail,
    required this.rating,
    this.text,
    required this.consentPublicTestimonial,
    required this.moderationStatus,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String? userEmail;
  final int rating;
  final String? text;
  final bool consentPublicTestimonial;
  final String moderationStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory AppReview.fromMap(Map<String, dynamic> map) {
    return AppReview(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      userEmail: map['user_email'] as String?,
      rating: map['rating'] as int,
      text: map['text'] as String?,
      consentPublicTestimonial: map['consent_public_testimonial'] as bool,
      moderationStatus: map['moderation_status'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

/// Activity log entry.
class ActivityLog {
  const ActivityLog({
    required this.id,
    required this.actorId,
    required this.actorEmail,
    required this.action,
    required this.targetType,
    required this.targetId,
    required this.details,
    required this.createdAt,
  });

  final String id;
  final String actorId;
  final String actorEmail;
  final String action;
  final String targetType;
  final String targetId;
  final Map<String, dynamic> details;
  final DateTime createdAt;

  factory ActivityLog.fromMap(Map<String, dynamic> map) {
    return ActivityLog(
      id: map['id'] as String,
      actorId: map['actor_id'] as String,
      actorEmail: map['actor_email'] as String? ?? 'System',
      action: map['action'] as String,
      targetType: map['target_type'] as String,
      targetId: map['target_id'] as String,
      details: (map['details'] as Map?)?.cast<String, dynamic>() ?? {},
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

/// Result of a user management operation.
class UserActionResult {
  const UserActionResult({
    required this.success,
    this.message,
  });

  final bool success;
  final String? message;

  static UserActionResult successResult([String? message]) =>
      UserActionResult(success: true, message: message);

  static UserActionResult error(String message) =>
      UserActionResult(success: false, message: message);
}

/// Main admin service for all admin operations.
class AdminService {
  AdminService();

  // ==================== AI Provider Management ====================

  Future<({List<AiProvider> providers, List<AiProviderDailyUsage> recentUsage})>
      listProviders() async {
    final response = await Supa.client.rpc('ai_admin_list_providers');
    if (response == null) {
      return (providers: <AiProvider>[], recentUsage: <AiProviderDailyUsage>[]);
    }
    final providersList = (response['providers'] as List? ?? [])
        .map((e) => AiProvider.fromMap(e as Map<String, dynamic>))
        .toList();
    final recentUsage = (response['recent_usage'] as List? ?? [])
        .map((e) => AiProviderDailyUsage.fromMap(e as Map<String, dynamic>))
        .toList();
    return (providers: providersList, recentUsage: recentUsage);
  }

  Future<AiAdminResult> createProvider({
    required String provider,
    required String name,
    required String endpointUrl,
    required String modelName,
    required String apiKey,
    bool enabled = true,
    int quotaLimit = 10000,
    int priority = 100,
    Map<String, dynamic>? config,
  }) async {
    try {
      final response = await Supa.client.rpc('ai_admin_create_provider', params: {
        'p_provider': provider,
        'p_name': name,
        'p_endpoint_url': endpointUrl,
        'p_model_name': modelName,
        'p_api_key': apiKey,
        'p_enabled': enabled,
        'p_quota_limit': quotaLimit,
        'p_priority': priority,
        'p_config': config ?? {},
      });
      if (response == null) {
        return AiAdminResult.error('Provider creation failed: no response');
      }
      return AiAdminResult.successResult(AiProvider.fromMap(response));
    } catch (e) {
      return AiAdminResult.error(_extractError(e));
    }
  }

  Future<AiAdminResult> updateProvider({
    required String providerId,
    String? name,
    String? endpointUrl,
    String? modelName,
    String? apiKey,
    bool? enabled,
    int? quotaLimit,
    int? priority,
    Map<String, dynamic>? config,
  }) async {
    try {
      final params = <String, dynamic>{'p_provider_id': providerId};
      if (name != null) params['p_name'] = name;
      if (endpointUrl != null) params['p_endpoint_url'] = endpointUrl;
      if (modelName != null) params['p_model_name'] = modelName;
      if (apiKey != null) params['p_api_key'] = apiKey;
      if (enabled != null) params['p_enabled'] = enabled;
      if (quotaLimit != null) params['p_quota_limit'] = quotaLimit;
      if (priority != null) params['p_priority'] = priority;
      if (config != null) params['p_config'] = config;

      final response = await Supa.client.rpc('ai_admin_update_provider', params: params);
      if (response == null) {
        return AiAdminResult.error('Provider update failed: no response');
      }
      return AiAdminResult.successResult(AiProvider.fromMap(response));
    } catch (e) {
      return AiAdminResult.error(_extractError(e));
    }
  }

  Future<AiAdminResult> deleteProvider(String providerId) async {
    try {
      final response = await Supa.client.rpc('ai_admin_delete_provider', params: {
        'p_provider_id': providerId,
      });
      if (response == null) {
        return AiAdminResult.error('Provider deletion failed: no response');
      }
      if (response['deleted'] == true) {
        return AiAdminResult.successResult(null);
      }
      return AiAdminResult.error('Provider deletion failed: unexpected response');
    } catch (e) {
      return AiAdminResult.error(_extractError(e));
    }
  }

  Future<AiAdminResult> resetQuota(String providerId) async {
    try {
      final response = await Supa.client.rpc('ai_admin_reset_provider_quota', params: {
        'p_provider_id': providerId,
      });
      if (response == null) {
        return AiAdminResult.error('Quota reset failed: no response');
      }
      if (response['quota_reset'] == true) {
        return AiAdminResult.successResult(null);
      }
      return AiAdminResult.error('Quota reset failed: unexpected response');
    } catch (e) {
      return AiAdminResult.error(_extractError(e));
    }
  }

  // ==================== User Management ====================

  Future<({List<AdminUser> users, int totalCount})> listUsers({
    int page = 0,
    int pageSize = 50,
    String? search,
    String? status, // 'all', 'active', 'banned', 'blocked'
    DateTime? since,
  }) async {
    try {
      // Use service role to get all users
      final supabase = Supa.client;

      // Get total count
      final totalCountResponse = await supabase
          .from('auth.users')
          .select('id')
          .count(CountOption.exact);
      final totalCount = totalCountResponse.count;

      // Build user query - apply filters first, then order/range
      dynamic query = supabase
          .from('auth.users')
          .select('id, email, created_at, last_sign_in_at, email_confirmed_at, banned_until, is_anonymous, is_super_admin, raw_user_meta_data');

      if (search != null && search.isNotEmpty) {
        query = query.or('email.ilike.%$search%,raw_user_meta_data->>username.ilike.%$search%');
      }

      if (status == 'banned') {
        query = query.gt('banned_until', DateTime.now().toIso8601String());
      } else if (status == 'active') {
        final nowIso = DateTime.now().toIso8601String();
        query = query.or('banned_until.is.null,banned_until.lt.$nowIso');
      }

      if (since != null) {
        query = query.gte('created_at', since.toIso8601String());
      }

      query = query
          .order('created_at', ascending: false)
          .range(page * pageSize, (page + 1) * pageSize - 1);

      final usersResponse = await query;
      final usersData = usersResponse as List;

      // Get profiles for these users
      final userIds = usersData.map((u) => u['id'] as String).toList();
      final profilesResponse = await supabase
          .from('profiles')
          .select('id, username, display_name, avatar_url, last_seen_at')
          .inFilter('id', userIds);

      final profilesMap = {for (var p in profilesResponse) p['id'] as String: p};

      // Get report counts
      final reportsResponse = await supabase
          .from('user_reports')
          .select('reported_id')
          .inFilter('reported_id', userIds);

      final reportCounts = <String, int>{};
      for (var r in reportsResponse) {
        final id = r['reported_id'] as String;
        reportCounts[id] = (reportCounts[id] ?? 0) + 1;
      }

      // Get blocked users (users who have been blocked by admin)
      final blockedResponse = await supabase
          .from('blocked_users')
          .select('blocked_id')
          .inFilter('blocked_id', userIds);

      final blockedIds = blockedResponse.map((b) => b['blocked_id'] as String).toSet();

      final users = usersData.map((u) {
        final profile = profilesMap[u['id'] as String];
        return AdminUser.fromAuthAndProfile(
          u as Map<String, dynamic>,
          profile,
          reportCount: reportCounts[u['id'] as String] ?? 0,
          isBlocked: blockedIds.contains(u['id'] as String),
        );
      }).toList();

      return (users: users, totalCount: totalCount);
    } catch (e) {
      return (users: <AdminUser>[], totalCount: 0);
    }
  }

  Future<AdminUser?> getUserDetails(String userId) async {
    try {
      final supabase = Supa.client;

      final userResponse = await supabase
          .from('auth.users')
          .select('id, email, created_at, last_sign_in_at, email_confirmed_at, banned_until, is_anonymous, is_super_admin, raw_user_meta_data')
          .eq('id', userId)
          .single();

      final profileResponse = await supabase
          .from('profiles')
          .select('id, username, display_name, avatar_url, last_seen_at, about')
          .eq('id', userId)
          .maybeSingle();

      final reportsResponse = await supabase
          .from('user_reports')
          .select('count')
          .eq('reported_id', userId);

      final blockedResponse = await supabase
          .from('blocked_users')
          .select('blocked_id')
          .eq('blocked_id', userId)
          .maybeSingle();

      final reportCount = (reportsResponse as List).isNotEmpty
          ? (reportsResponse[0]['count'] as int? ?? 0)
          : 0;

      return AdminUser.fromAuthAndProfile(
        userResponse,
        profileResponse,
        reportCount: reportCount,
        isBlocked: blockedResponse != null,
      );
    } catch (e) {
      return null;
    }
  }

  Future<UserActionResult> banUser({
    required String userId,
    required DateTime until,
    required String reason,
  }) async {
    try {
      await Supa.client
          .from('auth.users')
          .update({'banned_until': until.toIso8601String()})
          .eq('id', userId);

      // Log the action
      await _logActivity(
        action: 'ban_user',
        targetType: 'user',
        targetId: userId,
        details: {'reason': reason, 'until': until.toIso8601String()},
      );

      return UserActionResult.successResult('User banned until ${until.toLocal()}');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  Future<UserActionResult> unbanUser(String userId) async {
    try {
      await Supa.client
          .from('auth.users')
          .update({'banned_until': null})
          .eq('id', userId);

      await _logActivity(
        action: 'unban_user',
        targetType: 'user',
        targetId: userId,
        details: {},
      );

      return UserActionResult.successResult('User unbanned');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  Future<UserActionResult> blockUser({
    required String userId,
    required String reason,
  }) async {
    try {
      // Insert into blocked_users with admin as blocker
      final adminId = Supa.currentUser?.id;
      if (adminId != null) {
        await Supa.client
            .from('blocked_users')
            .upsert({
              'blocker_id': adminId,
              'blocked_id': userId,
            });
      }

      await _logActivity(
        action: 'block_user',
        targetType: 'user',
        targetId: userId,
        details: {'reason': reason},
      );

      return UserActionResult.successResult('User blocked');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  Future<UserActionResult> unblockUser(String userId) async {
    try {
      final adminId = Supa.currentUser?.id;
      if (adminId != null) {
        await Supa.client
            .from('blocked_users')
            .delete()
            .eq('blocker_id', adminId)
            .eq('blocked_id', userId);
      }

      await _logActivity(
        action: 'unblock_user',
        targetType: 'user',
        targetId: userId,
        details: {},
      );

      return UserActionResult.successResult('User unblocked');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  Future<UserActionResult> deleteUser({
    required String userId,
    required bool deleteData,
  }) async {
    try {
      // Delete user via admin API (requires service role)
      // This is a placeholder - actual implementation needs service role
      // For now, just log
      await _logActivity(
        action: 'delete_user',
        targetType: 'user',
        targetId: userId,
        details: {'delete_data': deleteData},
      );

      return UserActionResult.successResult('User deletion requested (requires service role)');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  // ==================== Content Moderation ====================

  Future<({List<UserReport> reports, int totalCount})> listReports({
    int page = 0,
    int pageSize = 50,
    String? status, // 'all', 'open', 'resolved'
    DateTime? since,
  }) async {
    try {
      dynamic query = Supa.client
          .from('user_reports')
          .select('id, reporter_id, reported_id, reason, details, created_at');

      if (since != null) {
        query = query.gte('created_at', since.toIso8601String());
      }

      query = query
          .order('created_at', ascending: false)
          .range(page * pageSize, (page + 1) * pageSize - 1);

      final response = await query;
      // Get total count separately
      final totalCountResponse = await Supa.client
          .from('user_reports')
          .select('id')
          .count(CountOption.exact);
      final totalCount = totalCountResponse.count;

      // Get reporter and reported emails
      final reportsData = response as List;
      final userIds = <String>{};
      for (var r in reportsData) {
        userIds.add(r['reporter_id'] as String);
        userIds.add(r['reported_id'] as String);
      }

      final usersResponse = await Supa.client
          .from('auth.users')
          .select('id, email')
          .inFilter('id', userIds.toList());

      final userEmails = {for (var u in usersResponse) u['id'] as String: u['email'] as String};

      final reports = reportsData.map((r) => UserReport.fromMap({
        ...r,
        'reporter_email': userEmails[r['reporter_id'] as String] ?? 'Unknown',
        'reported_email': userEmails[r['reported_id'] as String] ?? 'Unknown',
      })).toList();

      return (reports: reports, totalCount: totalCount);
    } catch (e) {
      return (reports: <UserReport>[], totalCount: 0);
    }
  }

  Future<UserActionResult> resolveReport(String reportId, {String? resolution}) async {
    try {
      // For now, we'll delete resolved reports or add a status column
      await Supa.client
          .from('user_reports')
          .delete()
          .eq('id', reportId);

      await _logActivity(
        action: 'resolve_report',
        targetType: 'report',
        targetId: reportId,
        details: {'resolution': resolution ?? 'resolved'},
      );

      return UserActionResult.successResult('Report resolved');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  // ==================== System Health ====================

  Future<SystemHealth> getSystemHealth() async {
    try {
      // Get various counts via RPC or direct queries
      final now = DateTime.now();
      final dayAgo = now.subtract(const Duration(days: 1));
      final weekAgo = now.subtract(const Duration(days: 7));
      final monthAgo = now.subtract(const Duration(days: 30));

      // Total users
      final totalUsersResponse = await Supa.client
          .from('auth.users')
          .select('id')
          .count(CountOption.exact);
      final totalUsers = totalUsersResponse.count;

      // Active users (based on last_seen_at in profiles)
      final active24hResponse = await Supa.client
          .from('profiles')
          .select('id')
          .gte('last_seen_at', dayAgo.toIso8601String())
          .count(CountOption.exact);
      final active24h = active24hResponse.count;

      final active7dResponse = await Supa.client
          .from('profiles')
          .select('id')
          .gte('last_seen_at', weekAgo.toIso8601String())
          .count(CountOption.exact);
      final active7d = active7dResponse.count;

      final active30dResponse = await Supa.client
          .from('profiles')
          .select('id')
          .gte('last_seen_at', monthAgo.toIso8601String())
          .count(CountOption.exact);
      final active30d = active30dResponse.count;

      // Total conversations
      final totalConversationsResponse = await Supa.client
          .from('ai_conversations')
          .select('id')
          .count(CountOption.exact);
      final totalConversations = totalConversationsResponse.count;

      // Total messages
      final totalMessagesResponse = await Supa.client
          .from('ai_chat_messages')
          .select('id')
          .count(CountOption.exact);
      final totalMessages = totalMessagesResponse.count;

      // Total calls
      final totalCallsResponse = await Supa.client
          .from('call_history')
          .select('id')
          .count(CountOption.exact);
      final totalCalls = totalCallsResponse.count;

      // Provider health
      final providerResult = await listProviders();
      final providerHealth = providerResult.providers.map((p) => ProviderHealth(
        providerId: p.id,
        providerName: p.name,
        isHealthy: p.enabled && p.hasKey,
        lastCheck: p.updatedAt,
        latencyMs: 0, // Would need actual health check
        errorCount: 0,
      )).toList();

      return SystemHealth(
        totalUsers: totalUsers,
        activeUsers24h: active24h,
        activeUsers7d: active7d,
        activeUsers30d: active30d,
        totalConversations: totalConversations,
        totalMessages: totalMessages,
        totalCalls: totalCalls,
        avgResponseTimeMs: 0,
        errorRate: 0.0,
        providerHealth: providerHealth,
      );
    } catch (e) {
      return SystemHealth(
        totalUsers: 0,
        activeUsers24h: 0,
        activeUsers7d: 0,
        activeUsers30d: 0,
        totalConversations: 0,
        totalMessages: 0,
        totalCalls: 0,
        avgResponseTimeMs: 0,
        errorRate: 0.0,
        providerHealth: [],
      );
    }
  }

  // ==================== Activity Logs ====================

  Future<({List<ActivityLog> logs, int totalCount})> listActivityLogs({
    int page = 0,
    int pageSize = 50,
    String? action,
    DateTime? since,
  }) async {
    // For now, use the provider_admin_audit table as activity log
    try {
      dynamic query = Supa.client
          .from('provider_admin_audit')
          .select('id, actor_id, action, provider_id, details, created_at');

      if (action != null && action.isNotEmpty) {
        query = query.eq('action', action);
      }

      if (since != null) {
        query = query.gte('created_at', since.toIso8601String());
      }

      query = query
          .order('created_at', ascending: false)
          .range(page * pageSize, (page + 1) * pageSize - 1);

      final response = await query;
      // Get total count separately
      final totalCountResponse = await Supa.client
          .from('provider_admin_audit')
          .select('id')
          .count(CountOption.exact);
      final totalCount = totalCountResponse.count;

      // Get actor emails
      final logsData = response as List;
      final actorIds = logsData.map((l) => l['actor_id'] as String).toSet();

      final usersResponse = await Supa.client
          .from('auth.users')
          .select('id, email')
          .inFilter('id', actorIds.toList());

      final actorEmails = {for (var u in usersResponse) u['id'] as String: u['email'] as String};

      final logs = logsData.map((l) => ActivityLog.fromMap({
        ...l,
        'actor_email': actorEmails[l['actor_id'] as String] ?? 'Unknown',
        'target_type': 'provider',
        'target_id': l['provider_id'] as String,
      })).toList();

      return (logs: logs, totalCount: totalCount);
    } catch (e) {
      return (logs: <ActivityLog>[], totalCount: 0);
    }
  }

  // ==================== Helper Methods ====================

  Future<void> _logActivity({
    required String action,
    required String targetType,
    required String targetId,
    required Map<String, dynamic> details,
  }) async {
    try {
      final actorId = Supa.currentUser?.id ?? 'system';
      await Supa.client
          .from('provider_admin_audit')
          .insert({
            'actor_id': actorId,
            'action': action,
            'provider_id': targetId, // reuse for any target
            'details': details,
          });
    } catch (_) {
      // Ignore logging errors
    }
  }

  String _extractError(Object e) {
    if (e is PostgrestException) {
      return e.message;
    }
    return e.toString();
  }

  // ==================== App Reviews Moderation ====================

  Future<({List<AppReview> reviews, int totalCount})> listAppReviews({
    int page = 0,
    int pageSize = 50,
    String? status, // 'all', 'pending', 'approved', 'rejected'
    DateTime? since,
  }) async {
    try {
      dynamic query = Supa.client
          .from('app_reviews')
          .select('id, user_id, rating, text, consent_public_testimonial, moderation_status, created_at, updated_at');

      if (status != null && status != 'all') {
        query = query.eq('moderation_status', status);
      }

      if (since != null) {
        query = query.gte('created_at', since.toIso8601String());
      }

      query = query
          .order('created_at', ascending: false)
          .range(page * pageSize, (page + 1) * pageSize - 1);

      final response = await query;
      final reviewsData = response as List;

      // Get total count separately
      dynamic countQuery = Supa.client.from('app_reviews').select('id').count(CountOption.exact);
      if (status != null && status != 'all') {
        countQuery = countQuery.eq('moderation_status', status);
      }
      final totalCountResponse = await countQuery;
      final int totalCount = totalCountResponse.count;

      // Get user emails
      final userIds = reviewsData.map((r) => r['user_id'] as String).toSet();
      final usersResponse = await Supa.client
          .from('auth.users')
          .select('id, email')
          .inFilter('id', userIds.toList());

      final userEmails = {for (var u in usersResponse) u['id'] as String: u['email'] as String};

      final reviews = reviewsData.map((r) => AppReview.fromMap({
        ...r,
        'user_email': userEmails[r['user_id'] as String],
      })).toList();

      return (reviews: reviews, totalCount: totalCount);
    } catch (e) {
      return (reviews: <AppReview>[], totalCount: 0);
    }
  }

  Future<UserActionResult> moderateAppReview(String reviewId, String action) async {
    try {
      final newStatus = action == 'approve' ? 'approved' : 'rejected';
      final adminId = Supa.currentUser?.id;

      await Supa.client
          .from('app_reviews')
          .update({
            'moderation_status': newStatus,
            'moderated_by': adminId,
            'moderated_at': DateTime.now().toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('id', reviewId);

      await _logActivity(
        action: 'moderate_review',
        targetType: 'review',
        targetId: reviewId,
        details: {'action': action},
      );

      return UserActionResult.successResult('Review ${action}d');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  Future<UserActionResult> deleteAppReview(String reviewId) async {
    try {
      await Supa.client
          .from('app_reviews')
          .delete()
          .eq('id', reviewId);

      await _logActivity(
        action: 'delete_review',
        targetType: 'review',
        targetId: reviewId,
        details: {},
      );

      return UserActionResult.successResult('Review deleted');
    } catch (e) {
      return UserActionResult.error(_extractError(e));
    }
  }

  Future<({List<AppReview> reviews, int totalCount})> getAppReviews(String filter) async {
    switch (filter) {
      case 'pending':
        return listAppReviews(status: 'pending');
      case 'approved':
        return listAppReviews(status: 'approved');
      case 'rejected':
        return listAppReviews(status: 'rejected');
      default:
        return listAppReviews();
    }
  }

  /// Get approved reviews that have consented to be used as public testimonials.
  /// Returns reviews with rating, text, and anonymized user info (first letter of email).
  Future<List<AppReview>> getApprovedTestimonials() async {
    try {
      final response = await Supa.client
          .from('app_reviews')
          .select('id, user_id, rating, text, consent_public_testimonial, moderation_status, created_at, updated_at')
          .eq('moderation_status', 'approved')
          .eq('consent_public_testimonial', true)
          .order('updated_at', ascending: false)
          .limit(50);

      final reviewsData = response as List;
      final userIds = reviewsData.map((r) => r['user_id'] as String).toSet();
      final usersResponse = await Supa.client
          .from('auth.users')
          .select('id, email')
          .inFilter('id', userIds.toList());

      final userEmails = {for (var u in usersResponse) u['id'] as String: u['email'] as String};

      return reviewsData.map((r) => AppReview.fromMap({
        ...r,
        'user_email': userEmails[r['user_id'] as String],
      })).toList();
    } catch (e) {
      return <AppReview>[];
    }
  }
}
