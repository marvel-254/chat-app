import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:bro_chat/screens/chat/ai_chat_screen.dart';
import 'package:bro_chat/models/ai_chat.dart';
import 'package:bro_chat/services/ai/ai_chat_service.dart';

/// A fake AiChatService that works without Supabase initialization for testing.
/// Implements only the methods/signatures that AiChatService actually declares.
class _FakeAiChatService implements AiChatService {
  _FakeAiChatService();

  @override
  Future<AiChatResponse> sendTurn({
    required String conversationId,
    required List<AiChatMessage> messages,
    required bool saveHistory,
  }) async {
    return AiChatResponse(
      assistantMessage: 'Test response',
      conversationId: conversationId,
      saved: false,
      limits: AiQuotaSnapshot(
        rateRemaining: 10,
        conversationRemaining: 5,
        dailyRemaining: 50,
      ),
    );
  }

  @override
  Future<List<AiSavedConversation>> listSavedConversations() async => [];

  @override
  Future<List<AiChatMessage>> loadMessages(String conversationId) async => [];

  @override
  Future<void> deleteConversation(String conversationId) async {}

  @override
  Future<AiProviderDisclosure?> fetchProviderDisclosure() async => null;

  @override
  Future<AiQuotaDetails?> fetchQuotaDetails() async => null;

  @override
  Future<List<StarterPrompt>> fetchStarterPrompts() async => [
        StarterPrompt(id: '1', label: 'Explain quantum computing', prompt: 'Explain quantum computing in simple terms'),
        StarterPrompt(id: '2', label: 'Write a haiku', prompt: 'Write a haiku about coding'),
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpAiChatScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AiChatScreen(service: _FakeAiChatService()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('AiChatScreen renders without exceptions', (tester) async {
    await pumpAiChatScreen(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Meet Bestie'), findsOneWidget);
  });

  testWidgets('Welcome panel has starter prompts with tooltips',
      (tester) async {
    await pumpAiChatScreen(tester);

    expect(
      find.byWidgetPredicate(
        (w) =>
            w is ActionChip &&
            w.tooltip != null &&
            w.tooltip!.contains('Use this prompt'),
      ),
      findsWidgets,
    );
  });

  testWidgets('Send button and composer are present and keyboard traversable',
      (tester) async {
    await pumpAiChatScreen(tester);

    expect(find.byKey(const Key('bestie-composer')), findsOneWidget);
    expect(find.byKey(const Key('bestie-send-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('bestie-composer')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Composer and app bar actions have tooltips',
      (tester) async {
    await pumpAiChatScreen(tester);

    expect(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'AI provider disclosure',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Saved conversations',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Start a new chat',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Send message',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Large text scaling does not cause overflow', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
        child: MaterialApp(home: AiChatScreen(service: _FakeAiChatService())),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Narrow layout (360dp) does not overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpAiChatScreen(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reduced motion renders cleanly', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(home: AiChatScreen(service: _FakeAiChatService())),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Starter prompt ActionChips have padded touch targets',
      (tester) async {
    await pumpAiChatScreen(tester);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is ActionChip &&
            w.materialTapTargetSize == MaterialTapTargetSize.padded,
      ),
      findsWidgets,
    );
  });
}
