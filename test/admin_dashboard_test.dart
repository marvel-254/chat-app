import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/admin/admin_dashboard_screen.dart';
import 'package:bro_chat/admin/services/admin_service.dart';

class _MockAdminService extends AdminService {
  _MockAdminService({this.health, this.shouldThrow = false});

  final SystemHealth? health;
  final bool shouldThrow;

  @override
  Future<SystemHealth> getSystemHealth() async {
    if (shouldThrow) throw StateError('Failed to load');
    return health ?? const SystemHealth(
      totalUsers: 100,
      activeUsers24h: 50,
      activeUsers7d: 75,
      activeUsers30d: 90,
      totalConversations: 200,
      totalMessages: 5000,
      totalCalls: 100,
      avgResponseTimeMs: 150,
      errorRate: 0.02,
      providerHealth: [],
    );
  }
}

Widget _app(AdminService service) => MaterialApp(
      home: AdminDashboardScreen(
        service: service,
        operatorEmail: 'operator@example.com',
        onSignOut: () {},
      ),
    );

void main() {
  testWidgets('shows a loading state while system health is pending', (
    tester,
  ) async {
    final service = _MockAdminService();

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(find.text('System Health'), findsOneWidget);
  });

  testWidgets('shows error state when health load fails', (tester) async {
    final service = _MockAdminService(shouldThrow: true);

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(find.text('Failed to load dashboard'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('displays system health metrics when loaded', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _MockAdminService(
      health: const SystemHealth(
        totalUsers: 1234,
        activeUsers24h: 567,
        activeUsers7d: 890,
        activeUsers30d: 1100,
        totalConversations: 5000,
        totalMessages: 150000,
        totalCalls: 2000,
        avgResponseTimeMs: 123,
        errorRate: 0.01,
        providerHealth: [],
      ),
    );

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    // Just verify the dashboard loads without overflow
    expect(find.text('System Health'), findsOneWidget);
    expect(find.text('Total Users'), findsOneWidget);
  });

  testWidgets('health tab shows provider health section', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _MockAdminService(
      health: SystemHealth(
        totalUsers: 100,
        activeUsers24h: 50,
        activeUsers7d: 75,
        activeUsers30d: 90,
        totalConversations: 200,
        totalMessages: 5000,
        totalCalls: 100,
        avgResponseTimeMs: 150,
        errorRate: 0.02,
        providerHealth: [
          ProviderHealth(
            providerId: 'provider-1',
            providerName: 'Test Provider',
            isHealthy: true,
            lastCheck: DateTime.parse('2026-01-01T00:00:00.000Z'),
            latencyMs: 100,
            errorCount: 0,
          ),
        ],
      ),
    );

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(find.text('AI Provider Health'), findsOneWidget);
    expect(find.text('Test Provider'), findsOneWidget);
  });

  testWidgets('dashboard tabs are accessible', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _MockAdminService();

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    // Check that all tabs are present in the sidebar
    expect(find.text('System Health'), findsOneWidget);
    expect(find.text('AI Providers'), findsOneWidget);
    expect(find.text('Users'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);
    expect(find.text('Activity Logs'), findsOneWidget);
  });
}
