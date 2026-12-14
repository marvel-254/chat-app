import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/ai_chat.dart';
import 'providers/edge_client.dart';
import 'supabase.dart';

abstract interface class AiConversationStore {
  Future<List<AiSavedConversation>> listSavedConversations();
  Future<List<AiChatMessage>> loadMessages(String conversationId);
  Future<void> deleteConversation(String conversationId);
}

class SupabaseAiConversationStore implements AiConversationStore {
  SupabaseAiConversationStore({SupabaseClient? client})
      : _client = client ?? Supa.client;

  final SupabaseClient _client;

  String get _userId {
    final id = Supa.currentUser?.id;
    if (id == null) throw StateError('A signed-in user is required.');
    return id;
  }

  @override
  Future<List<AiSavedConversation>> listSavedConversations() async {
    final rows = await _client
        .from('ai_conversations')
        .select('id,title,updated_at')
        .eq('user_id', _userId)
        .order('updated_at', ascending: false)
        .limit(100);
    return rows
        .map((row) =>
            AiSavedConversation.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  @override
  Future<List<AiChatMessage>> loadMessages(String conversationId) async {
    final rows = await _client
        .from('ai_chat_messages')
        .select('role,content')
        .eq('user_id', _userId)
        .eq('conversation_id', conversationId)
        .order('sequence', ascending: true);
    return rows
        .map((row) => AiChatMessage.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    await _client
        .from('ai_conversations')
        .delete()
        .eq('user_id', _userId)
        .eq('id', conversationId);
  }
}

class AiChatFailure implements Exception {
  const AiChatFailure({
    required this.code,
    required this.message,
    this.status,
    this.limits,
  });

  final String code;
  final String message;
  final int? status;
  final AiQuotaSnapshot? limits;

  factory AiChatFailure.fromFunctionException(FunctionException exception) {
    return AiChatFailure.fromResponse(
      status: exception.status,
      details: exception.details,
    );
  }

  factory AiChatFailure.fromResponse({
    required int status,
    required Object? details,
  }) {
    final body = switch (details) {
      final Map value => Map<String, dynamic>.from(value),
      _ => const <String, dynamic>{},
    };
    final code = body['code'] is String ? body['code'] as String : '';
    AiQuotaSnapshot? limits;
    if (body['limits'] is Map) {
      try {
        limits = AiQuotaSnapshot.fromJson(
          Map<String, dynamic>.from(body['limits'] as Map),
        );
      } on FormatException {
        limits = null;
      }
    }

    return AiChatFailure(
      code: code.isEmpty ? 'request_failed' : code,
      message: _messageFor(code, status),
      status: status,
      limits: limits,
    );
  }

  static String _messageFor(String code, int status) => switch (code) {
        'rate_limit' =>
          'You are sending messages too quickly. Try again shortly.',
        'conversation_limit' =>
          'This conversation reached its turn limit. Start a new chat to continue.',
        'daily_limit' => 'You have reached today’s chat allowance.',
        'conversation_unavailable' => 'This saved conversation is unavailable.',
        'request_too_large' ||
        'context_too_large' =>
          'This message or conversation is too long. Shorten it and try again.',
        'upstream_timeout' =>
          'Bestie took too long to respond. Please try again.',
        'save_failed' =>
          'Your reply could not be saved. Please try again later.',
        _ when status == 401 =>
          'Sign in again to continue chatting with Bestie.',
        _ when status == 413 =>
          'This request is too large. Shorten it and try again.',
        _ => 'Bestie is temporarily unavailable. Please try again later.',
      };
}

class AiChatService {
  AiChatService({
    EdgeInvoker? invoker,
    AiConversationStore? conversations,
  })  : _invoker = invoker ?? supabaseEdgeInvoke,
        _conversations = conversations ?? SupabaseAiConversationStore();

  final EdgeInvoker _invoker;
  final AiConversationStore _conversations;

  Future<AiChatResponse> sendTurn({
    required String conversationId,
    required List<AiChatMessage> messages,
    required bool saveHistory,
  }) async {
    try {
      final response = await _invoker('ai-chat', {
        'conversationId': conversationId,
        'saveHistory': saveHistory,
        'messages': messages.map((message) => message.toJson()).toList(),
      });
      return AiChatResponse.fromJson(response);
    } on FunctionException catch (error) {
      throw AiChatFailure.fromFunctionException(error);
    }
  }

  Future<List<AiSavedConversation>> listSavedConversations() =>
      _conversations.listSavedConversations();

  Future<List<AiChatMessage>> loadMessages(String conversationId) =>
      _conversations.loadMessages(conversationId);

  Future<void> deleteConversation(String conversationId) =>
      _conversations.deleteConversation(conversationId);

  Future<AiProviderDisclosure?> fetchProviderDisclosure() async {
    try {
      final response = await _invoker('ai-provider-disclosure', {});
      final disclosureJson = response['disclosure'];
      if (disclosureJson is! Map) return null;
      return AiProviderDisclosure.fromJson(
        Map<String, dynamic>.from(disclosureJson),
      );
    } on FunctionException {
      return null;
    }
  }

  Future<AiQuotaDetails?> fetchQuotaDetails() async {
    try {
      final response = await _invoker('ai-quota-details', {});
      final quotaJson = response['quota'];
      if (quotaJson is! Map) return null;
      return AiQuotaDetails.fromJson(Map<String, dynamic>.from(response));
    } on FunctionException {
      return null;
    }
  }

  Future<List<StarterPrompt>> fetchStarterPrompts() async {
    try {
      final response = await _invoker('ai-starter-prompts', {});
      final promptsJson = response['prompts'];
      if (promptsJson is! List) return const [];
      return promptsJson
          .whereType<Map>()
          .map((map) => StarterPrompt.fromJson(Map<String, dynamic>.from(map)))
          .toList();
    } on FunctionException {
      return const [];
    }
  }
}
