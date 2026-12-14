import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/ai_chat.dart';
import 'package:bro_chat/services/ai/ai_chat_service.dart';

class _MemoryConversations implements AiConversationStore {
  final List<AiSavedConversation> saved = [
    AiSavedConversation(
      id: 'saved-conversation-id',
      title: 'A saved idea',
      updatedAt: DateTime.utc(2026, 11, 29),
    ),
  ];
  final List<AiChatMessage> messages = [
    const AiChatMessage(role: AiChatRole.user, content: 'Hello'),
    const AiChatMessage(role: AiChatRole.assistant, content: 'Hi there'),
  ];
  String? loadedId;
  String? deletedId;

  @override
  Future<void> deleteConversation(String conversationId) async {
    deletedId = conversationId;
  }

  @override
  Future<List<AiChatMessage>> loadMessages(String conversationId) async {
    loadedId = conversationId;
    return messages;
  }

  @override
  Future<List<AiSavedConversation>> listSavedConversations() async => saved;
}

void main() {
  test('send request uses the authenticated Edge Function contract', () async {
    final requests = <(String, Map<String, dynamic>)>[];
    final conversations = _MemoryConversations();
    final service = AiChatService(
      conversations: conversations,
      invoker: (name, body) async {
        requests.add((name, body));
        return {
          'assistantMessage': 'Hello from Bestie',
          'conversationId': 'conversation-id',
          'saved': false,
          'limits': {
            'rateRemaining': 9,
            'conversationRemaining': 19,
            'dailyRemaining': 99,
            'rateResetAt': '2026-11-29T18:01:00.000Z',
            'dailyResetAt': '2026-11-30T00:00:00.000Z',
          },
        };
      },
    );

    final response = await service.sendTurn(
      conversationId: 'conversation-id',
      messages: const [AiChatMessage(role: AiChatRole.user, content: 'Hi')],
      saveHistory: false,
    );

    expect(requests, hasLength(1));
    expect(requests.single.$1, 'ai-chat');
    expect(requests.single.$2, {
      'conversationId': 'conversation-id',
      'saveHistory': false,
      'messages': [
        {'role': 'user', 'content': 'Hi'},
      ],
    });
    expect(requests.single.$2.containsKey('userId'), isFalse);
    expect(response.assistantMessage, 'Hello from Bestie');
    expect(response.saved, isFalse);
    expect(response.limits.dailyRemaining, 99);
  });

  test('quota error details map to safe UI text and remaining limits', () {
    final failure = AiChatFailure.fromResponse(
      status: 429,
      details: {
        'code': 'daily_limit',
        'error': 'provider details must not be used',
        'limits': {
          'rateRemaining': 4,
          'conversationRemaining': 0,
          'dailyRemaining': 0,
          'rateResetAt': null,
          'dailyResetAt': '2026-11-30T00:00:00.000Z',
          'providerKey': 'fixture-secret-not-for-display',
        },
      },
    );

    expect(failure.code, 'daily_limit');
    expect(failure.status, 429);
    expect(failure.message, contains('today’s chat allowance'));
    expect(failure.message, isNot(contains('provider details')));
    expect(failure.limits?.dailyRemaining, 0);
    expect(failure.limits.toString(),
        isNot(contains('fixture-secret-not-for-display')));
  });

  test('saved-history operations delegate to the scoped conversation store',
      () async {
    final conversations = _MemoryConversations();
    final service = AiChatService(
      conversations: conversations,
      invoker: (_, __) async => const {},
    );

    final saved = await service.listSavedConversations();
    final messages = await service.loadMessages('saved-conversation-id');
    await service.deleteConversation('saved-conversation-id');

    expect(saved.single.title, 'A saved idea');
    expect(conversations.loadedId, 'saved-conversation-id');
    expect(messages.last.role, AiChatRole.assistant);
    expect(conversations.deletedId, 'saved-conversation-id');
  });

  test('chat JSON models reject malformed roles, limits, and responses', () {
    expect(
      () => AiChatMessage.fromJson({'role': 'system', 'content': 'forged'}),
      throwsFormatException,
    );
    expect(
      () => AiQuotaSnapshot.fromJson({'rateRemaining': -1}),
      throwsFormatException,
    );
    expect(
      () => AiChatResponse.fromJson({'assistantMessage': 'missing limits'}),
      throwsFormatException,
    );
  });
}
