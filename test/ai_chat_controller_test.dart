import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/ai_chat.dart';
import 'package:bro_chat/screens/chat/ai_chat_controller.dart';
import 'package:bro_chat/services/ai_chat_service.dart';

class _MemoryStore implements AiConversationStore {
  final saved = [
    AiSavedConversation(
      id: 'saved-id',
      title: 'Saved topic',
      updatedAt: DateTime.utc(2026, 11, 29),
    ),
  ];
  final messages = const [
    AiChatMessage(role: AiChatRole.user, content: 'Stored question'),
    AiChatMessage(role: AiChatRole.assistant, content: 'Stored answer'),
  ];
  String? deletedId;

  @override
  Future<void> deleteConversation(String conversationId) async {
    deletedId = conversationId;
  }

  @override
  Future<List<AiChatMessage>> loadMessages(String conversationId) async =>
      messages;

  @override
  Future<List<AiSavedConversation>> listSavedConversations() async => saved;
}

Map<String, dynamic> _response(String conversationId, {bool saved = false}) => {
      'assistantMessage': 'Bestie answer',
      'conversationId': conversationId,
      'saved': saved,
      'limits': {
        'rateRemaining': 9,
        'conversationRemaining': 19,
        'dailyRemaining': 99,
        'rateResetAt': null,
        'dailyResetAt': null,
      },
    };

void main() {
  test('unsaved conversations stay transient and only commit complete turns',
      () async {
    final requests = <Map<String, dynamic>>[];
    final service = AiChatService(
      conversations: _MemoryStore(),
      invoker: (_, body) async {
        requests.add(body);
        return _response(body['conversationId'] as String);
      },
    );
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    expect(controller.saveHistory, isFalse);
    expect(await controller.sendTurn('  Hello  '), isTrue);
    expect(requests.single['saveHistory'], isFalse);
    expect(controller.messages.map((message) => message.role), [
      AiChatRole.user,
      AiChatRole.assistant,
    ]);
    expect(controller.messages.first.content, 'Hello');
    expect(controller.isSavedConversation, isFalse);
  });

  test('turns remain editable after a quota failure', () async {
    final limits = AiQuotaSnapshot(
      rateRemaining: 3,
      conversationRemaining: 0,
      dailyRemaining: 0,
    );
    final service = AiChatService(
      conversations: _MemoryStore(),
      invoker: (_, __) async => throw AiChatFailure(
        code: 'daily_limit',
        message: 'Daily limit reached.',
        status: 429,
        limits: limits,
      ),
    );
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    expect(await controller.sendTurn('Please save this as a draft'), isFalse);
    expect(controller.messages, isEmpty);
    expect(controller.error, 'Daily limit reached.');
    expect(controller.errorIsLimit, isTrue);
    expect(controller.limits?.dailyRemaining, 0);
  });

  test('saving is user-controlled and remains on for saved conversations',
      () async {
    final requests = <Map<String, dynamic>>[];
    final service = AiChatService(
      conversations: _MemoryStore(),
      invoker: (_, body) async {
        requests.add(body);
        return _response(body['conversationId'] as String, saved: true);
      },
    );
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    controller.setSaveHistory(true);
    expect(await controller.sendTurn('Remember this conversation'), isTrue);
    expect(requests.single['saveHistory'], isTrue);
    expect(controller.isSavedConversation, isTrue);
    expect(controller.canChangeSaveHistory, isFalse);

    controller.startNewConversation();
    expect(controller.saveHistory, isFalse);
    expect(controller.messages, isEmpty);
  });

  test('saved conversation can be opened and deleted by its owner', () async {
    final store = _MemoryStore();
    final controller = AiChatController(
      service: AiChatService(
        conversations: store,
        invoker: (_, __) async => const {},
      ),
    );
    addTearDown(controller.dispose);

    await controller.loadSavedConversations();
    await controller.openSavedConversation('saved-id');
    expect(controller.conversationId, 'saved-id');
    expect(controller.saveHistory, isTrue);
    expect(controller.messages.last.content, 'Stored answer');

    await controller.deleteSavedConversation('saved-id');
    expect(store.deletedId, 'saved-id');
    expect(controller.isSavedConversation, isFalse);
    expect(controller.messages, isEmpty);
  });
}
