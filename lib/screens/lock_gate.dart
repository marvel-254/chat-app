import 'dart:async';

import 'package:flutter/material.dart';
import '../services/app_lock.dart';
import '../services/app_lock_controller.dart';
import '../services/secure_screen.dart';

/// Full-screen lock overlay for BRO.
///
/// Serves three jobs:
///  1. App-level lock (hosted over the whole router in main.dart).
///  2. Per-chat identity confirmation (chat_screen.dart).
///  3. Chat-lock gate (individual locked conversations).
///
/// Design notes:
/// * Branded, calm, minimal — no oversized glass cards, no heavy gradients.
/// * PIN dots instead of a raw text field; rounds-based entry, auto-submit
///   once the expected length is reached.
/// * Biometric unlock button only when the device supports it and the user
///   has enabled it.
/// * Progressive lockout messaging with a live countdown.
/// * Android back can never dismiss the gate (`PopScope(canPop:false)`).
/// * Reduced-motion variants skip the looped pulse and scale animations.
class LockGate extends StatefulWidget {
  const LockGate({
    super.key,
    required this.title,
    required this.reason,
    required this.onUnlocked,
    this.allowSkip = false,
    this.setupMode = false,
  });

  final String title;
  final String reason;
  final VoidCallback onUnlocked;

  /// Whether to show a "Not now" fallback (used for non-critical gates such
  /// as per-chat lock where the user can postpone).
  final bool allowSkip;

  /// When true, behaves like a PIN *creation* flow (two-step setup) instead
  /// of an unlock flow. Called by Settings before enabling the lock.
  final bool setupMode;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate>
    with SingleTickerProviderStateMixin {
  final _enteredPin = <int>[];
  String? _error;
  bool _busy = false;
  bool _supportsBiometrics = false;
  bool _biometricsEnabled = false;
  bool _switcherProtection = true;
  Timer? _debounce;
  int _stage = 0;
  String? _firstPin;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
    lowerBound: 0.94,
    upperBound: 1.0,
  )..repeat(reverse: true);

  late final Animation<double> _scaleIn = CurvedAnimation(
    parent: _pulse,
    curve: Curves.easeInOutSine,
  );

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final supportsBio = await AppLock.isBiometricAvailable();
    final bioEnabled = await AppLock.isBiometricEnabledLocally();
    final switcher = await AppLock.switcherProtection();
    if (!mounted) return;
    setState(() {
      _supportsBiometrics = supportsBio;
      _biometricsEnabled = bioEnabled;
      _switcherProtection = switcher;
    });
    if (!widget.setupMode && supportsBio && bioEnabled) {
      await _tryBiometric();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Re-assert the OS-level protection whenever the pref could have changed
    // (e.g. settings screen toggled it underneath). FLAG_SECURE is cheap and
    // idempotent; failures are swallowed by SecureScreen itself.
    _applySwitcherProtection();
  }

  void _applySwitcherProtection() {
    if (_switcherProtection) {
      unawaited(SecureScreen.enable());
    } else {
      unawaited(SecureScreen.disable());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  bool get _reduceMotion =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  void _addDigit(int digit, int length) {
    if (_busy || _enteredPin.length >= length) return;
    setState(() {
      _enteredPin.add(digit);
      _error = null;
    });
    if (_enteredPin.length == length) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 120), _submitPin);
    }
  }

  void _backspace() {
    if (_busy || _enteredPin.isEmpty) return;
    setState(() => _enteredPin.removeLast());
  }

  int get _expectedLength => 4;

  Future<void> _submitPin() async {
    if (_busy) return;
    if (_enteredPin.length < _expectedLength) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    AppLockController.instance.setAuthInProgress(true);
    try {
      final input = _enteredPin.join();
      if (widget.setupMode) {
        await _handleSetup(input);
        return;
      }
      final result = await AppLock.unlock(
        reason: widget.reason,
        pin: input,
        requireBiometricFallback: false,
      );
      if (!mounted) return;
      if (result.success) {
        _unlock();
        return;
      }
      final lockedOut = await AppLock.isLockedOut();
      setState(() {
        _busy = false;
        _enteredPin.clear();
        _error = lockedOut
            ? 'Too many incorrect attempts. Try again shortly.'
            : 'That PIN is incorrect.';
      });
    } finally {
      AppLockController.instance.setAuthInProgress(false);
    }
  }

  Future<void> _handleSetup(String input) async {
    if (_stage == 0) {
      final validation = AppLock.validatePin(input);
      if (validation != null) {
        setState(() {
          _busy = false;
          _enteredPin.clear();
          _error = validation;
        });
        return;
      }
      _firstPin = input;
      _stage = 1;
      setState(() {
        _busy = false;
        _enteredPin.clear();
        _error = null;
      });
      return;
    }
    if (input != _firstPin) {
      _firstPin = null;
      _stage = 0;
      setState(() {
        _busy = false;
        _enteredPin.clear();
        _error = 'The two PINs did not match. Try again.';
      });
      return;
    }
    try {
      await AppLock.setPin(input);
      setState(() => _busy = false);
      _unlock();
    } catch (e) {
      setState(() {
        _busy = false;
        _enteredPin.clear();
        _error = e is ArgumentError
            ? e.message.toString()
            : "We couldn't save that PIN. Try again.";
      });
    }
  }

  void _unlock() {
    if (!mounted) return;
    _debounce?.cancel();
    final delay = _reduceMotion ? Duration.zero : const Duration(milliseconds: 180);
    Future.delayed(delay, () {
      if (!mounted) return;
      widget.onUnlocked();
    });
  }

  Future<void> _tryBiometric() async {
    if (_busy) return;
    AppLockController.instance.setAuthInProgress(true);
    try {
      final ok = await AppLock.authenticate(reason: widget.reason);
      if (ok && mounted) _unlock();
    } finally {
      AppLockController.instance.setAuthInProgress(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final title = widget.title.isEmpty ? 'BRO is locked' : widget.title;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Block back entirely. The gate is never dismissible by navigation.
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 520;
              return SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 20 : 28,
                        vertical: compact ? 24 : 32,
                      ),
                      child: Column(
                        children: [
                          const Spacer(),
                          _BroLockMark(
                            pulse: widget.setupMode ? null : _scaleIn,
                            reduceMotion: _reduceMotion,
                          ),
                          const SizedBox(height: 18),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: cs.onSurface,
                              fontSize: compact ? 20 : 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _subtitle(cs),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 14,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 28),
                          _PinDots(
                            length: _expectedLength,
                            filled: _enteredPin.length,
                            error: _error != null,
                            success: _busy && _error == null,
                            reduceMotion: _reduceMotion,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 14),
                            _ErrorLine(text: _error!, color: cs.error),
                          ],
                          const SizedBox(height: 16),
                          _Keypad(
                            onDigit: (d) =>
                                _addDigit(d, _expectedLength),
                            onBackspace: _backspace,
                            onBiometric: (_supportsBiometrics &&
                                    _biometricsEnabled &&
                                    !widget.setupMode)
                                ? _tryBiometric
                                : null,
                            busy: _busy,
                            reduceMotion: _reduceMotion,
                          ),
                          if (widget.allowSkip) ...[
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: _busy ? null : widget.onUnlocked,
                              child: const Text('Not now'),
                            ),
                          ],
                          const SizedBox(height: 12),
                          const Spacer(),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  String _subtitle(ColorScheme cs) {
    if (widget.setupMode) {
      return _stage == 0
          ? 'Choose a 4-digit PIN'
          : 'Enter it again to confirm';
    }
    if (_supportsBiometrics && _biometricsEnabled) {
      return 'Use biometrics or your BRO PIN';
    }
    return 'Enter your BRO PIN';
  }
}

class _BroLockMark extends StatelessWidget {
  const _BroLockMark({this.pulse, required this.reduceMotion});

  final Animation<double>? pulse;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mark = Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Icon(Icons.lock_rounded, size: 34, color: cs.primary),
    );
    if (reduceMotion) return mark;
    return ScaleTransition(
      scale: pulse ?? const AlwaysStoppedAnimation(1),
      child: mark,
    );
  }
}

class _PinDots extends StatelessWidget {
  const _PinDots({
    required this.length,
    required this.filled,
    required this.error,
    required this.success,
    required this.reduceMotion,
  });

  final int length;
  final int filled;
  final bool error;
  final bool success;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < length; i++)
          AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            width: 14,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < filled
                  ? (error ? cs.error : cs.primary)
                  : Colors.transparent,
              border: Border.all(
                color: i < filled
                    ? (error ? cs.error : cs.primary)
                    : cs.outline.withValues(alpha: 0.5),
                width: 1.6,
              ),
            ),
          ),
      ],
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: Text(
        text,
        key: ValueKey(text),
        textAlign: TextAlign.center,
        style: TextStyle(color: color, fontSize: 13, height: 1.3),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.onDigit,
    required this.onBackspace,
    required this.busy,
    required this.reduceMotion,
    this.onBiometric,
  });

  final void Function(int) onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onBiometric;
  final bool busy;
  final bool reduceMotion;

  static const _rows = [
    [1, 2, 3],
    [4, 5, 6],
    [7, 8, 9],
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget keyButton(Widget child, {VoidCallback? onTap}) {
      return GestureDetector(
        onTap: busy ? null : onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedOpacity(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 120),
          opacity: busy ? 0.4 : 1,
          child: SizedBox(
            width: 72,
            height: 60,
            child: Center(child: child),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in _rows)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final digit in row)
                keyButton(
                  Text(
                    '$digit',
                    style: TextStyle(
                      color: cs.onSurface,
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () => onDigit(digit),
                ),
            ],
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            keyButton(
              onBiometric == null
                  ? const SizedBox.shrink()
                  : Icon(Icons.fingerprint, color: cs.primary, size: 26),
              onTap: onBiometric,
            ),
            keyButton(
              Text(
                '0',
                style: TextStyle(
                  color: cs.onSurface,
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => onDigit(0),
            ),
            keyButton(
              Icon(Icons.backspace_outlined,
                  color: cs.onSurfaceVariant, size: 24),
              onTap: onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}

/// Two-step PIN setup used when turning app lock on and when changing PIN.
/// Kept for backward-compat with chat_screen's unlock flow. Prefer the
/// full-branded [LockGate(setupMode: true)] flow.
Future<bool> promptSetPin(BuildContext context) async {
  final saved = <bool>[];
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 380,
        height: 480,
        child: LockGate(
          title: 'Choose your PIN',
          reason: 'Set a PIN to protect BRO',
          setupMode: true,
          onUnlocked: () {
            saved.add(true);
            Navigator.of(context).pop(true);
          },
        ),
      ),
    ),
  );
  return saved.isNotEmpty || ok == true;
}
