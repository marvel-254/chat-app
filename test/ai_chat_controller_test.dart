import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/ai_chat.dart';
import 'package:bro_chat/screens/chat/ai_chat_controller.dart'
    show AiChatController;
import 'package:bro_chat/services/ai/ai_chat_service.dart';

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
  int listCallCount = 0;

  @override
  Future<void> deleteConversation(String conversationId) async {
    deletedId = conversationId;
  }

  @override
  Future<List<AiChatMessage>> loadMessages(String conversationId) async =>
      messages;

  @override
  Future<List<AiSavedConversation>> listSavedConversations() async {
    listCallCount++;
    return saved;
  }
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

Map<String, dynamic> _emptyPromptsResponse() => {'prompts': []};

Map<String, dynamic> _emptyDisclosureResponse() => {
      'disclosure': {
        'providerName': 'Test Provider',
        'providerPrivacyUrl': 'https://example.com/privacy',
      },
    };

Map<String, dynamic> _emptyQuotaResponse() => {
      'quota': {
        'rateRemaining': 10,
        'conversationRemaining': 20,
        'dailyRemaining': 100,
        'rateResetAt': '2026-11-29T18:01:00.000Z',
        'dailyResetAt': '2026-11-30T00:00:00.000Z',
      },
      'fetchedAt': '2026-11-29T18:00:00.000Z',
      'refreshAvailable': true,
    };

AiChatService _createService(
    Map<String, Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)>
        handlers) {
  return AiChatService(
    conversations: _MemoryStore(),
    invoker: (name, body) async {
      final handler = handlers[name];
      if (handler != null) {
        return handler(name, body);
      }
      switch (name) {
        case 'ai-starter-prompts':
          return _emptyPromptsResponse();
        case 'ai-provider-disclosure':
          return _emptyDisclosureResponse();
        case 'ai-quota-details':
          return _emptyQuotaResponse();
        case 'ai-conversations':
          return {'saved': []};
        default:
          return _response(body['conversationId'] as String);
      }
    },
  );
}

void main() {
  test('unsaved conversations stay transient and only commit complete turns',
      () async {
    final requests = <Map<String, dynamic>>[];
    final service = _createService({
      'ai-chat': (_, body) async {
        requests.add(body);
        return _response(body['conversationId'] as String);
      },
    });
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
      rateResetAt: null,
      dailyResetAt: null,
    );
    final service = _createService({
      'ai-chat': (_, __) async => throw AiChatFailure(
        code: 'daily_limit',
        message: 'Daily limit reached.',
        status: 429,
        limits: limits,
      ),
    });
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
    final service = _createService({
      'ai-chat': (_, body) async {
        requests.add(body);
        return _response(body['conversationId'] as String, saved: true);
      },
    });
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
        invoker: (name, body) async {
          switch (name) {
            case 'ai-starter-prompts':
              return _emptyPromptsResponse();
            case 'ai-provider-disclosure':
              return _emptyDisclosureResponse();
            case 'ai-quota-details':
              return _emptyQuotaResponse();
            default:
              return _response(body['conversationId'] as String);
          }
        },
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

  test('starter prompts load and expose prompt list', () async {
    final prompts = [
      StarterPrompt(
        id: 'p1',
        label: 'Draft a message',
        prompt: 'Help me draft a polite follow-up email.',
        category: 'writing',
      ),
      StarterPrompt(
        id: 'p2',
        label: 'Brainstorm ideas',
        prompt: 'Give me 5 ideas for a weekend project.',
        category: 'creative',
      ),
    ];
    var callCount = 0;
    final service = _createService({
      'ai-starter-prompts': (name, body) async {
        callCount++;
        return {'prompts': prompts.map((p) => p.toJson()).toList()};
      },
    });
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    await controller.loadStarterPrompts();
    expect(callCount, 1);
    expect(controller.starterPrompts.length, 2);
    expect(controller.starterPrompts.first.id, 'p1');
    expect(controller.starterPrompts.first.prompt,
        'Help me draft a polite follow-up email.');
  });

  test('provider disclosure loads and exposes details', () async {
    var callCount = 0;
    final service = _createService({
      'ai-provider-disclosure': (name, body) async {
        callCount++;
        return {
          'disclosure': {
            'providerName': 'Test AI',
            'providerPrivacyUrl': 'https://test.ai/privacy',
            'retentionDescription': '30 days',
            'retentionUrl': 'https://test.ai/retention',
            'dataProcessingDescription': 'Processed in EU',
          }
        };
      },
    });
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    await controller.loadProviderDisclosure();
    expect(callCount, 1);
    expect(controller.providerDisclosure, isNotNull);
    expect(controller.providerDisclosure!.providerName, 'Test AI');
    expect(controller.providerDisclosure!.retentionDescription, '30 days');
    expect(controller.providerDisclosure!.dataProcessingDescription,
        'Processed in EU');
  });

  test('quota details load and update limits with fetch timestamp', () async {
    var callCount = 0;
    final service = _createService({
      'ai-quota-details': (name, body) async {
        callCount++;
        return {
          'quota': {
            'rateRemaining': 5,
            'conversationRemaining': 10,
            'dailyRemaining': 50,
            'rateResetAt': '2026-11-29T18:05:00.000Z',
            'dailyResetAt': '2026-11-30T00:00:00.000Z',
          },
          'fetchedAt': '2026-11-29T18:00:00.000Z',
          'refreshAvailable': true,
        };
      },
    });
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    await controller.loadQuota();
    expect(callCount, 1);
    expect(controller.limits, isNotNull);
    expect(controller.limits!.rateRemaining, 5);
    expect(controller.limits!.conversationRemaining, 10);
    expect(controller.limits!.dailyRemaining, 50);
    expect(controller.quotaFetchedAt, isNotNull);
  });

  test('isAtLimit and nextResetAt reflect quota state', () async {
    final limits = AiQuotaSnapshot(
      rateRemaining: 10,
      conversationRemaining: 10,
      dailyRemaining: 0,
      rateResetAt: null,
      dailyResetAt: DateTime.parse('2027-01-01T00:00:00.000Z'),
    );
    final service = _createService({
      'ai-chat': (name, body) async => throw AiChatFailure(
        code: 'daily_limit',
        message: 'Daily limit reached.',
        status: 429,
        limits: limits,
      ),
    });
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    await controller.sendTurn('test');
    expect(controller.isAtLimit, isTrue);
    expect(controller.nextResetAt, isNotNull);
    expect(controller.nextResetAt, DateTime.parse('2027-01-01T00:00:00.000Z'));
  });

  test('retryLoadSavedConversations prevents duplicate loads', () async {
    final store = _MemoryStore();
    final service = AiChatService(
      conversations: store,
      invoker: (name, body) async {
        switch (name) {
          case 'ai-starter-prompts':
            return _emptyPromptsResponse();
          case 'ai-provider-disclosure':
            return _emptyDisclosureResponse();
          case 'ai-quota-details':
            return _emptyQuotaResponse();
          default:
            return _response(body['conversationId'] as String);
        }
      },
    );
    final controller = AiChatController(service: service);
    addTearDown(controller.dispose);

    await controller.retryLoadSavedConversations();
    expect(store.listCallCount, 1);
    expect(controller.isRetryingHistory, isFalse);
  });
}