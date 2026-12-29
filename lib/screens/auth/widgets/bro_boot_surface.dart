import 'package:flutter/material.dart';

import '../../../widgets/premium_loader.dart';

/// The in-app startup surface shown while the first auth state is restored.
///
/// This is a brand-continuous fallback for the web entry splash, not a second
/// splash screen. The shared loader keeps startup copy, reduced-motion behavior,
/// and the BRO visual language identical to other screen-level loading states.
class BroBootSurface extends StatelessWidget {
  const BroBootSurface({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: const PremiumLoader(
        label: 'Getting everything ready',
        showBackdrop: true,
      ),
    );
  }
}
