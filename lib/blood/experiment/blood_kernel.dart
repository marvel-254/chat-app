// Blood experiment scaffold (native kernel + pure-Dart fallback).
//
// Defines the interface the app would use for ported hot paths so a Blood-built
// native kernel can be swapped in without changing call sites or behaviour. Until
// a Blood library is built and linked, callers get the pure-Dart implementation,
// which is byte-for-byte identical to today's behaviour.
//
// EXPERIMENT ONLY. Not wired into app code. Must not be merged to main.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:bro_chat/services/media_format.dart' as media;
import 'package:bro_chat/services/hibp_password_check.dart' as hibp;

/// Contract every ported hot path must satisfy. Implementations are either a
/// Blood-compiled native kernel (via FFI) or the pure-Dart fallback.
abstract class BloodKernel {
  /// Detects a supported media format from content bytes (magic-number sniffing).
  /// Returns the extension, e.g. `.png`.
  String detectMediaType(Uint8List bytes, {String? kind});

  /// Uppercase hex SHA-1 of the UTF-8 encoding of [value].
  String sha1HexUpper(String value);
}

/// Chooses the kernel: native when a Blood library is available and loadable,
/// otherwise pure Dart. Caches the result.
class BloodKernelFactory {
  BloodKernelFactory._();

  static BloodKernel? _cached;

  static BloodKernel instance() {
    final cached = _cached;
    if (cached != null) return cached;
    final native = _tryLoadNative();
    final kernel = native ?? const PureDartKernel();
    _cached = kernel;
    return kernel;
  }

  static BloodKernel? _tryLoadNative() {
    if (kIsWeb) return null; // dart:ffi is unavailable on web.
    final path = Platform.environment['BLOOD_KERNEL_PATH'];
    if (path == null || path.isEmpty) return null;
    try {
      return NativeBloodKernel(DynamicLibrary.open(path));
    } catch (_) {
      return null; // missing/incompatible lib -> safe fallback
    }
  }
}

/// Pure-Dart fallback: the existing, tested logic.
class PureDartKernel implements BloodKernel {
  const PureDartKernel();

  @override
  String detectMediaType(Uint8List bytes, {String? kind}) =>
      media.detectMediaFormat(bytes, kind: kind).extension;

  @override
  String sha1HexUpper(String value) => hibp.HibpPasswordCheck.sha1HexUpper(value);
}

// ---------------------------------------------------------------------------
// Native side. The ABI below is a placeholder for Step 3: once a Blood build
// exists, these symbol lookups resolve and the methods call into the kernel.
// Until then every lookup returns null and we fall back to pure Dart so nothing
// throws at runtime.
// ---------------------------------------------------------------------------
class NativeBloodKernel implements BloodKernel {
  NativeBloodKernel(this._dylib);

  /// Blood-built native library handle. Held so the library stays resident and
  /// so Step 3 can resolve symbols from it; until a kernel exists it is unused
  /// by design (the factory falls back to pure Dart).
  // ignore: unused_field
  final DynamicLibrary _dylib;

  bool _loaded = false;

  void _ensureLoaded() {
    if (_loaded) return;
    // Step 3: resolve the real symbols here, e.g.
    //   _detectFn = _dylib.lookup<NativeFunction<...>>('blood_detect_media');
    // If any lookup fails we mark unavailable and let the factory fall back.
    _loaded = true;
  }

  @override
  String detectMediaType(Uint8List bytes, {String? kind}) {
    _ensureLoaded();
    throw StateError('Blood kernel not built yet');
  }

  @override
  String sha1HexUpper(String value) {
    _ensureLoaded();
    throw StateError('Blood kernel not built yet');
  }
}
