import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/ai_chat.dart';
import 'package:bro_chat/screens/chat/ai_chat_screen.dart';
import 'package:bro_chat/services/ai_chat_service.dart';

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

Map<String, dynamic> _response(
  String conversationId, {
  required bool saved,
  String assistantMessage = 'Bestie answered clearly.',
}) =>
    {
      'assistantMessage': assistantMessage,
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

Widget _app(
  AiChatService service, {
  Future<void> Function(String text)? copyMessage,
  Future<void> Function(String text)? shareMessage,
}) =>
    MaterialApp(
      home: AiChatScreen(
        service: service,
        copyMessage: copyMessage,
        shareMessage: shareMessage,
      ),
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

  testWidgets('message actions copy and share only the selected formatted response',
      (tester) async {
    _setPhoneViewport(tester);
    const responseText = 'Use this code:\n\n```dart\nprint("hi");\n```';
    final service = _createService(
      chatResponses: () => [
        _response(
          'test-conversation-id',
          saved: false,
          assistantMessage: responseText,
        ),
      ],
    );
    final copied = <String>[];
    final shared = <String>[];

    await tester.pumpWidget(_app(
      service,
      copyMessage: (text) async {
        copied.add(text);
      },
      shareMessage: (text) async {
        shared.add(text);
      },
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('bestie-composer')), 'Question');
    final sendButton = find.byKey(const Key('bestie-send-button'));
    await tester.ensureVisible(sendButton);
    await tester.pumpAndSettle();
    await tester.tap(sendButton);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('bestie-message-list')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Message actions'), findsOneWidget);
    expect(copied, isEmpty);
    expect(shared, isEmpty);
    await tester.ensureVisible(find.byTooltip('Message actions'));
    await tester.tap(find.byTooltip('Message actions'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bestie-share-preview')), findsOneWidget);
    expect(find.textContaining('Only this Bestie response will be shared'),
        findsOneWidget);
    final previewText = tester.widget<SelectableText>(
      find.descendant(
        of: find.byKey(const Key('bestie-share-preview')),
        matching: find.byType(SelectableText),
      ),
    );
    expect(previewText.data, responseText);
    final copyAction = find.byKey(const Key('bestie-copy-message-action'));
    await tester.ensureVisible(copyAction);
    await tester.tap(copyAction);
    await tester.pumpAndSettle();
    expect(copied, [responseText]);
    expect(shared, isEmpty);
    expect(find.text('Copied to clipboard'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Message actions'));
    await tester.tap(find.byTooltip('Message actions'));
    await tester.pumpAndSettle();
    final shareAction = find.byKey(const Key('bestie-share-message-action'));
    await tester.ensureVisible(shareAction);
    await tester.tap(shareAction);
    await tester.pumpAndSettle();
    expect(shared, [responseText]);
    expect(copied, [responseText]);
  });

  testWidgets('copy and share failures show a recoverable message', (tester) async {
    _setPhoneViewport(tester);
    final service = _createService(
      chatResponses: () => [_response('test-conversation-id', saved: false)],
    );
    await tester.pumpWidget(_app(
      service,
      copyMessage: (_) async => throw Exception('clipboard unavailable'),
      shareMessage: (_) async => throw Exception('share unavailable'),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('bestie-composer')), 'Question');
    final sendButton = find.byKey(const Key('bestie-send-button'));
    await tester.ensureVisible(sendButton);
    await tester.pumpAndSettle();
    await tester.tap(sendButton);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('bestie-message-list')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip('Message actions'));
    await tester.tap(find.byTooltip('Message actions'));
    await tester.pumpAndSettle();
    final copyAction = find.byKey(const Key('bestie-copy-message-action'));
    await tester.ensureVisible(copyAction);
    await tester.tap(copyAction);
    await tester.pumpAndSettle();
    expect(find.text('Could not copy this message. Please try again.'), findsOneWidget);
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip('Message actions'));
    await tester.tap(find.byTooltip('Message actions'));
    await tester.pumpAndSettle();
    final shareAction = find.byKey(const Key('bestie-share-message-action'));
    await tester.ensureVisible(shareAction);
    await tester.tap(shareAction);
    await tester.pumpAndSettle();
    expect(find.text('Could not open sharing. Please try again.'), findsOneWidget);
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