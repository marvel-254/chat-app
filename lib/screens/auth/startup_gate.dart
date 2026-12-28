import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/app_boot_bridge.dart';
import 'widgets/bro_boot_surface.dart';
import 'widgets/bro_wordmark.dart';

/// Shows a real Flutter surface while the remaining app state is initialized.
///
/// Supabase must be initialized before the router is built because the router
/// reads the current session. This gate deliberately starts *after* that step:
/// local preferences and the profile-status request must not keep the HTML
/// splash on screen before Flutter has painted anything.
class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    required this.initialize,
    required this.onReady,
    this.timeout = const Duration(seconds: 12),
  });

  final Future<void> Function() initialize;
  final VoidCallback onReady;
  final Duration timeout;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool _loading = true;
  bool _started = false;
  bool _completed = false;

  Future<void> _start() async {
    if (!mounted) return;
    if (_started) {
      setState(() {
        _loading = true;
      });
    }
    _started = true;

    try {
      await widget.initialize().timeout(widget.timeout);
      if (!mounted || _completed) return;
      _completed = true;
      widget.onReady();
    } catch (error) {
      debugPrint('BRO startup initialization failed: $error');
      if (!mounted || _completed) return;
      setState(() => _loading = false);
      // Reveal the retryable Flutter error instead of leaving the HTML splash
      // covering it until its own fallback timer expires.
      WidgetsBinding.instance.addPostFrameCallback((_) => appBootReady());
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: _loading
          ? const BroBootSurface()
          : _StartupError(onRetry: () => unawaited(_start())),
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BroWordmark(),
                const SizedBox(height: 24),
                Icon(Icons.cloud_off_outlined, color: scheme.primary, size: 48),
                const SizedBox(height: 16),
                Text(
                  "We couldn't finish starting BRO",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Check your connection and try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
