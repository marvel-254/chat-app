import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/ai_chat.dart';
import 'package:bro_chat/screens/chat/ai_chat_screen.dart';
import 'package:bro_chat/services/ai/ai_chat_service.dart';

class _MemoryStore implements AiConversationStore {
  final List<AiSavedConversation> saved = [
    AiSavedConversation(
      id: 'saved-id',
      title: 'Stored conversation',
      updatedAt: DateTime.utc(2026, 11, 29),
    ),
  ];
  final List<AiChatMessage> messages = const [
    AiChatMessage(role: AiChatRole.user, content: 'Stored question'),
    AiChatMessage(role: AiChatRole.assistant, content: 'Stored answer'),
  ];
  String? deletedId;

  @override
  Future<void> deleteConversation(String conversationId) async {
    deletedId = conversationId;
    saved.removeWhere((conversation) => conversation.id == conversationId);
  }

  @override
  Future<List<AiChatMessage>> loadMessages(String conversationId) async =>
      messages;

  @override
  Future<List<AiSavedConversation>> listSavedConversations() async => saved;
}

Map<String, dynamic> _response(String conversationId, {required bool saved}) =>
    {
      'assistantMessage': 'Bestie answered clearly.',
      'conversationId': conversationId,
      'saved': saved,
      'limits': {
        'rateRemaining': 8,
        'conversationRemaining': 18,
        'dailyRemaining': 98,
        'rateResetAt': '2026-11-29T18:01:00.000Z',
        'dailyResetAt': '2026-11-30T00:00:00.000Z',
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

Widget _app(AiChatService service) => MaterialApp(
      home: AiChatScreen(service: service),
    );

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

AiChatService _createService({
  required List<Map<String, dynamic>> Function() chatResponses,
  List<Map<String, dynamic>> Function()? promptsResponses,
  List<Map<String, dynamic>> Function()? disclosureResponses,
  List<Map<String, dynamic>> Function()? quotaResponses,
}) {
  final cr = chatResponses;
  final pr = promptsResponses ?? (() => [_emptyPromptsResponse()]);
  final dr = disclosureResponses ?? (() => [_emptyDisclosureResponse()]);
  final qr = quotaResponses ?? (() => [_emptyQuotaResponse()]);
  var ci = 0, pi = 0, di = 0, qi = 0;
  return AiChatService(
    conversations: _MemoryStore(),
    invoker: (name, body) async {
      switch (name) {
        case 'ai-starter-prompts':
          final responses = pr();
          return responses[pi++ % responses.length];
        case 'ai-provider-disclosure':
          final responses = dr();
          return responses[di++ % responses.length];
        case 'ai-quota-details':
          final responses = qr();
          return responses[qi++ % responses.length];
        case 'ai-chat':
          final responses = cr();
          return {
            ...responses[ci++ % responses.length],
            'conversationId': body['conversationId'],
            'saved': body['saveHistory'],
          };
        default:
          return _response(body['conversationId'] as String, saved: false);
      }
    },
  );
}

void main() {
  testWidgets('sends an unsaved Bestie turn and presents returned quota state',
      (tester) async {
    _setPhoneViewport(tester);
    final chatResponses = <Map<String, dynamic>>[
      _response('test-conversation-id', saved: false),
    ];
    final service = _createService(chatResponses: () => chatResponses);

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    expect(find.text('Meet Bestie'), findsOneWidget);
    expect(
      tester
          .widget<Switch>(find.byKey(const Key('bestie-save-history-switch')))
          .value,
      isFalse,
    );

    await tester.enterText(
      find.byKey(const Key('bestie-composer')),
      'What should I ask Bestie?',
    );
    final sendButton = find.byKey(const Key('bestie-send-button'));
    await tester.ensureVisible(sendButton);
    await tester.pumpAndSettle();
    await tester.tap(sendButton);
    await tester.pumpAndSettle();

    expect(find.text('What should I ask Bestie?'), findsOneWidget);
    expect(find.text('Bestie answered clearly.'), findsOneWidget);
    expect(find.textContaining('8 this minute'), findsOneWidget);
  });

  testWidgets('history choice persists turns only after opt-in', (tester) async {
    _setPhoneViewport(tester);
    final chatResponses = <Map<String, dynamic>>[
      _response('test-conversation-id', saved: true),
    ];
    final service = _createService(chatResponses: () => chatResponses);

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bestie-save-history-switch')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('bestie-composer')), 'Save this chat');
    final sendButton = find.byKey(const Key('bestie-send-button'));
    await tester.ensureVisible(sendButton);
    await tester.pumpAndSettle();
    await tester.tap(sendButton);
    await tester.pumpAndSettle();

    expect(find.text('Saved conversation'), findsOneWidget);
    expect(
      tester
          .widget<Switch>(find.byKey(const Key('bestie-save-history-switch')))
          .onChanged,
      isNull,
    );
  });

  testWidgets('loads and deletes saved history from the history sheet',
      (tester) async {
    _setPhoneViewport(tester);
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
          case 'ai-chat':
            return _response(
              body['conversationId'] as String,
              saved: body['saveHistory'] as bool,
            );
          default:
            return _response(body['conversationId'] as String, saved: false);
        }
      },
    );

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Saved conversations'));
    await tester.pumpAndSettle();
    expect(find.text('Stored conversation'), findsOneWidget);

    await tester.tap(find.text('Stored conversation'));
    await tester.pumpAndSettle();
    expect(find.text('Stored question'), findsOneWidget);
    expect(find.text('Stored answer'), findsOneWidget);

    await tester.tap(find.byTooltip('Saved conversations'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete saved conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(store.deletedId, 'saved-id');
    expect(find.text('No saved conversations yet.'), findsOneWidget);
  });
}