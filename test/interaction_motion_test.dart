import 'package:bro_chat/ui/motion.dart';
import 'package:bro_chat/ui/states.dart';
import 'package:bro_chat/widgets/button_anchor_menu.dart';
import 'package:bro_chat/widgets/hold_to_delete_button.dart';
import 'package:bro_chat/widgets/unrolling_search_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('hold-to-delete cancels a short press and completes a hold',
      (tester) async {
    var confirmations = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: HoldToDeleteButton(
              duration: const Duration(milliseconds: 300),
              onConfirm: () {
                confirmations++;
              },
            ),
          ),
        ),
      ),
    );

    final shortPress = await tester.startGesture(
      tester.getCenter(find.byType(HoldToDeleteButton)),
    );
    // Establish the animation's first frame before advancing its duration.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await shortPress.up();
    await tester.pump();
    expect(confirmations, 0);

    final longPress = await tester.startGesture(
      tester.getCenter(find.byType(HoldToDeleteButton)),
    );
    // Establish the animation's first frame before advancing its duration.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 340));
    await longPress.up();
    await tester.pump();
    expect(confirmations, 1);
  });

  testWidgets('anchored menu opens from its button and returns a selection',
      (tester) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ButtonAnchorMenu<String>(
              items: const [
                AnchoredMenuItem<String>(
                  value: 'edit',
                  label: 'Edit item',
                  icon: Icons.edit_outlined,
                ),
              ],
              onSelected: (value) {
                selected = value;
              },
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('More options'));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Edit item'), findsOneWidget);

    await tester.tap(find.text('Edit item'));
    await tester.pumpAndSettle();
    expect(selected, 'edit');
    expect(find.text('Edit item'), findsNothing);
  });

  testWidgets('search field unfolds on focus and clears its query',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: UnrollingSearchField(
                controller: controller,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    final fieldContainer = find.descendant(
      of: find.byType(UnrollingSearchField),
      matching: find.byType(AnimatedContainer),
    );
    expect(tester.getSize(fieldContainer).height, 48);
    await tester.tap(find.byType(TextField));
    // Build the expanded state before advancing its animation.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(tester.getSize(fieldContainer).height, greaterThan(48));

    await tester.enterText(find.byType(TextField), 'bro');
    await tester.pump();
    expect(find.byTooltip('Clear search'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(controller.text, isEmpty);
  });

  testWidgets('search results report when their unroll finishes collapsing',
      (tester) async {
    var expanded = true;
    var collapsed = 0;
    late StateSetter updateSlot;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              updateSlot = setState;
              return SearchUnroll(
                expanded: expanded,
                onCollapsed: () {
                  collapsed++;
                },
                child: const SizedBox(width: 100, height: 80),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    updateSlot(() {
      expanded = false;
    });
    await tester.pumpAndSettle();
    expect(collapsed, 1);
  });

  testWidgets('skeleton handoff swaps to loaded content', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SkeletonHandoff(
            loading: true,
            skeleton: const Text('skeleton'),
            child: const Text('loaded'),
          ),
        ),
      ),
    );
    expect(find.text('skeleton'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SkeletonHandoff(
            loading: false,
            skeleton: Text('skeleton'),
            child: Text('loaded'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('loaded'), findsOneWidget);
    expect(find.text('skeleton'), findsNothing);
  });

  test('elastic physics uses a spring and preserves parent physics', () {
    final physics = const ElasticScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
    expect(physics.spring.damping, lessThan(15));
    expect(physics.parent, isA<AlwaysScrollableScrollPhysics>());
    expect(physics.applyTo(null), isA<ElasticScrollPhysics>());
  });
}
