/// Logfire telemetry service using OpenTelemetry for Flutter/Dart.
///
/// Sends traces to Logfire EU region via OTLP over HTTP.
/// Project: twistedoliver211fs/starter-project
/// Token: pylf_v1_eu_lxK45rByBmKJF3WZyF8RDXcfD7kx7sscr2vbcsvQ8mkZ
library;

import 'dart:async';

import 'package:dartastic_opentelemetry/dartastic_opentelemetry.dart' as otel;
import 'package:flutter/foundation.dart';

/// Logfire EU endpoint for twistedoliver211fs/starter-project
const _logfireEndpoint = 'https://logfire-eu.pydantic.dev';

/// Write token scoped to twistedoliver211fs/starter-project.
const _logfireWriteToken = 'pylf_v1_eu_lxK45rByBmKJF3WZyF8RDXcfD7kx7sscr2vbcsvQ8mkZ';

final _ready = Completer<bool>();

/// Future that completes when telemetry is ready to use.
final Future<bool> logfireReady = _ready.future;

/// Bootstrap Logfire telemetry (non-blocking).
void bootstrapLogfireTelemetry() {
  // Use Future.microtask for non-blocking initialization
  Future.microtask(() => _initialize());
}

Future<void> _initialize() async {
  try {
    final config = otel.OtlpHttpExporterConfig(
      endpoint: '$_logfireEndpoint/v1/traces',
      headers: {'Authorization': _logfireWriteToken},
    );

    final exporter = otel.OtlpHttpSpanExporter(config);

    await otel.OTel.initialize(
      serviceName: 'bro_chat',
      endpoint: _logfireEndpoint,
      spanProcessor: otel.BatchSpanProcessor(exporter),
    );

    debugPrint(
      'Logfire: OpenTelemetry active → https://logfire-eu.pydantic.dev/twistedoliver211fs/starter-project',
    );

    _emitOnboardingSpan();
    _ready.complete(true);
  } catch (e, st) {
    debugPrint('Logfire init failed (non-fatal): $e\n$st');
    _ready.complete(false);
  }
}

void _emitOnboardingSpan() {
  try {
    final tracer = otel.OTel.tracer();
    final span = tracer.startSpan('simplified_onboarding');
    span.setStringAttribute('app.event', 'instrumentation_setup');
    span.setStringAttribute('app.name', 'bro_chat');
    span.setStringAttribute('environment.type', 'mobile');
    span.setStatus(otel.SpanStatusCode.Ok);
    Future.microtask(span.end);
  } catch (e) {
    debugPrint('Logfire span error (non-fatal): $e');
  }
}

/// Shutdown telemetry gracefully.
Future<void> shutdownLogfireTelemetry() async {
  try {
    await otel.OTel.shutdown();
  } catch (e) {
    debugPrint('Logfire shutdown error: $e');
  }
}

/// Emit a trace span for an async operation.
Future<T> traceOperation<T>(
  String name,
  Future<T> Function() operation, {
  Map<String, Object>? attributes,
}) async {
  // Wait for telemetry to be ready, but don't block indefinitely
  final isReady = await _ready.future;
  if (!isReady) {
    return operation();
  }

  final tracer = otel.OTel.tracer();
  final span = tracer.startSpan(name);
  try {
    if (attributes != null) {
      for (final entry in attributes.entries) {
        _setSpanAttribute(span, entry.key, entry.value);
      }
    }
    final result = await operation();
    span.setStatus(otel.SpanStatusCode.Ok);
    return result;
  } catch (e, st) {
    span.recordException(e, stackTrace: st);
    span.setStatus(otel.SpanStatusCode.Error, e.toString());
    rethrow;
  } finally {
    span.end();
  }
}

/// Helper to set span attributes with proper type handling.
void _setSpanAttribute(
  otel.APISpan span,
  String key,
  Object value,
) {
  switch (value) {
    case String s:
      span.setStringAttribute(key, s);
    case bool b:
      span.setBoolAttribute(key, b);
    case int i:
      span.setIntAttribute(key, i);
    case double d:
      span.setDoubleAttribute(key, d);
    case List<String> l:
      span.setStringListAttribute(key, l);
    case List<bool> l:
      span.setBoolListAttribute(key, l);
    case List<int> l:
      span.setIntListAttribute(key, l);
    case List<double> l:
      span.setDoubleListAttribute(key, l);
    default:
      span.setStringAttribute(key, value.toString());
  }
}

/// Emit a trace span for a synchronous operation.
T traceSync<T>(
  String name,
  T Function() operation, {
  Map<String, Object>? attributes,
}) {
  // OpenTelemetry spans work without blocking - if initialization
  // hasn't completed yet, startSpan creates a no-op span that records
  // nothing until the SDK is ready
  final tracer = otel.OTel.tracer();
  final span = tracer.startSpan(name);
  try {
    if (attributes != null) {
      for (final entry in attributes.entries) {
        _setSpanAttribute(span, entry.key, entry.value);
      }
    }
    final result = operation();
    span.setStatus(otel.SpanStatusCode.Ok);
    return result;
  } catch (e, st) {
    span.recordException(e, stackTrace: st);
    span.setStatus(otel.SpanStatusCode.Error, e.toString());
    rethrow;
  } finally {
    span.end();
  }
}