import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/ui/motion.dart';
import 'package:bro_chat/ui/page_transitions.dart';

void main() {
  testWidgets('page transition uses a subtle fade and slide', (tester) async {
    final route = PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) => const SizedBox(),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: false),
        child: Builder(
          builder: (context) =>
              const BroPageTransitionsBuilder().buildTransitions<void>(
            route,
            context,
            AlwaysStoppedAnimation<double>(0.5),
            AlwaysStoppedAnimation<double>(0),
            const SizedBox(),
          ),
        ),
      ),
    );

    expect(find.byType(FadeTransition), findsOneWidget);
    expect(find.byType(SlideTransition), findsOneWidget);
  });

  testWidgets('reduced motion bypasses page and micro-interactions',
      (tester) async {
    final route = PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) => const SizedBox(),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Theme(
          data: ThemeData(),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: Builder(
                builder: (context) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BroPageTransitionsBuilder().buildTransitions<void>(
                      route,
                      context,
                      AlwaysStoppedAnimation<double>(0.5),
                      AlwaysStoppedAnimation<double>(0),
                      const SizedBox(),
                    ),
                    const FadeSlideIn(child: Text('List item')),
                    const AnimatedSlideItem(child: Text('Staggered item')),
                    const PulseScale(child: Text('Unread count')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('List item'), findsOneWidget);
    expect(find.text('Staggered item'), findsOneWidget);
    expect(find.text('Unread count'), findsOneWidget);
    expect(find.byType(FadeTransition), findsNothing);
    expect(find.byType(SlideTransition), findsNothing);
    expect(find.byType(ScaleTransition), findsNothing);
  });

  testWidgets('wide layouts keep page transitions inside the workspace',
      (tester) async {
    final route = PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) => const SizedBox(),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(1440, 900),
          disableAnimations: false,
        ),
        child: Builder(
          builder: (context) =>
              const BroPageTransitionsBuilder().buildTransitions<void>(
            route,
            context,
            AlwaysStoppedAnimation<double>(0.5),
            AlwaysStoppedAnimation<double>(0),
            const SizedBox(),
          ),
        ),
      ),
    );

    expect(find.byType(FadeTransition), findsNothing);
    expect(find.byType(SlideTransition), findsNothing);
  });

  testWidgets('reduced motion does not run entrance controllers or timers',
      (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              FadeSlideIn(index: 4, child: Text('fade')),
              AnimatedSlideItem(index: 4, child: Text('slide')),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('disabling motion cancels a pending stagger', (tester) async {
    var reduced = false;
    late StateSetter update;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: AnimatedSlideItem(
                index: 3,
                staggerDelay: const Duration(milliseconds: 100),
                child: const Text('item'),
              ),
            ),
          );
        },
      ),
    );
    await tester.pump();

    update(() => reduced = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('item'), findsOneWidget);
  });
}
