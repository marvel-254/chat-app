# Testing

## Test Strategy

### 1. Unit Tests
- **Purpose**: Verify individual functions and methods work correctly
- **Coverage Target**: 80% minimum
- **Framework**: `flutter_test` + `test`
- **Location**: `test/` directory

### 2. Widget Tests
- **Purpose**: Verify UI components render and interact correctly
- **Coverage Target**: 70% minimum
- **Framework**: Flutter Widget Test
- **Location**: `test/widget/` directory

### 3. Integration Tests
- **Purpose**: Verify end-to-end user flows
- **Coverage Target**: Critical paths 100%
- **Framework**: `integration_test`
- **Location**: `integration_test/` directory

### 4. Mock Tests
- **Purpose**: Test with mocked dependencies
- **Framework**: `mockito`
- **Location**: `test/mocks/` directory

## Test Structure

### Unit Test Example
```dart
// test/services/supabase_service_test.dart
import 'package:test/test.dart';
import 'package:bro_chat/services/supabase_service.dart';

void main() {
  late SupabaseService service;

  setUp(() {
    service = SupabaseService();
  });

  group('Auth Tests', () {
    test('signup creates user', () async {
      // Arrange
      final email = 'test@example.com';
      final password = 'Password123';
      
      // Act
      final result = await service.signup(email, password);
      
      // Assert
      expect(result.user, isNotNull);
      expect(result.session, isNotNull);
    });
    
    test('login with invalid credentials fails', () async {
      // Act
      final result = await service.login('wrong@example.com', 'password');
      
      // Assert
      expect(result.user, isNull);
      expect(result.error, isNotNull);
    });
  });
}
```

### Widget Test Example
```dart
// test/widgets/conversation_tile_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/widgets/conversation_tile.dart';

void main() {
  testWidgets('ConversationTile displays correct data', (WidgetTester tester) async {
    // Build the widget
    await tester.pumpWidget(
      MaterialApp(home: ConversationTile(
        conversation: mockConversation,
        onTap: (_) {},
      )),
    );
    
    // Verify UI elements
    expect(find.text('General Chat'), findsOneWidget);
    expect(find.text('15 messages'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
  });
}
```

### Integration Test Example
```dart
// integration_test/messaging_test.dart
import 'integration_test.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('End-to-end messaging flow', (WidgetTester tester) async {
    // Launch app
    await tester.pumpWidget(const MyApp());
    
    // Navigate to chat
    await tester.tap(find.text('New Chat'));
    await tester.enterText(find.textField, 'test_user');
    await tester.tap(find.text('Start Conversation'));
    
    // Send message
    await tester.enterText(find.byType(TextField), 'Hello!');
    await tester.tap(find.icon(Icons.send));
    
    // Verify message appears
    expect(find.text('Hello!'), eventuallyMatches(findsOneWidget));
  });
}
```

## Test Data (Mocks)

### Mock Conversation
```dart
final mockConversation = Conversation(
  id: 'conv_123',
  type: 'one-to-one',
  name: 'Test User',
  avatarUrl: null,
  lastMessage: Message(
    id: 'msg_123',
    content: 'Hello!',
    senderId: 'user_456',
    createdAt: DateTime.now(),
    messageType: MessageType.text,
  ),
  participantCount: 2,
  unreadCount: 0,
);
```

### Mock Message
```dart
final mockMessage = Message(
  id: 'msg_456',
  conversationId: 'conv_123',
  senderId: 'user_789',
  content: 'Test message',
  messageType: MessageType.text,
  status: MessageStatus.delivered,
  createdAt: DateTime.now(),
);
```

## Test Commands

### Run Unit Tests
```bash
flutter test
```

### Run Widget Tests
```bash
flutter test test/widget/
```

### Run Integration Tests
```bash
flutter test integration_test/
```

### Generate Coverage Report
```bash
flutter test --coverage
# Generate HTML report
dart run coverage:html
```

## Test Mocking

### Mockito Setup
```dart
// Define mock
mixin MockSupabase on Mock, SupabaseService {
  @override
  Future<User> signUp(String email, String password);
  @override
  Future<User> signIn(String email, String password);
}

// Use in tests
final mockSupabase = MockSupabase();
when(mockSupabase.signUp(any, any)).thenAnswer((_) async => User(
  id: 'user_123',
  email: 'test@example.com',
));
```

### Test Dependencies (pubspec.yaml)
```yaml
dev_dependencies:
  flutter_test:
    sdk: flutter
  test: ^1.24.0
  mockito: ^5.4.0
  integration_test: ^2.1.0
```

## CI/CD Testing

### GitHub Actions Workflow
```yaml
name: Test

on: [push, pull_request]

jobs:
  test:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v3
      - uses: subosito/flutter-setup@v2
      - run: flutter pub get
      - run: flutter test
      - run: flutter test integration_test/
```

### Code Quality Checks
- `flutter analyze` for static analysis
- `flutter format` for code formatting
- Custom lint rules in `analysis_options.yaml`

## Test Guidelines

### Writing Good Tests
1. **One thing per test**: Each test should verify one behavior
2. **Descriptive names**: Use `should` or `when` in test names
3. **Independent tests**: Tests should not depend on each other
4. **Arrange-Act-Assert**: Clear structure for readability
5. **Edge cases**: Test boundary conditions and error paths

### Test Data Management
- Use `mockito` for creating test doubles
- Keep mock data in separate files
- Update mocks when API changes
- Document mock purposes

### Test Maintenance
- Review failing tests regularly
- Update tests when features change
- Remove obsolete test cases
- Ensure test data stays current
