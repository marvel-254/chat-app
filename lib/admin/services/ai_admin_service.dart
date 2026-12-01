import '../../services/providers/edge_client.dart';

class AiAdminStatus {
  const AiAdminStatus({
    required this.providerName,
    required this.configured,
    required this.activeVersion,
    required this.rotatedAt,
    required this.connectivity,
    required this.rotationHistory,
    required this.metrics,
  });

  final String providerName;
  final bool configured;
  final int? activeVersion;
  final DateTime? rotatedAt;
  final String connectivity;
  final List<AiKeyRotation> rotationHistory;
  final AiAdminMetrics metrics;

  factory AiAdminStatus.fromMap(Map<String, dynamic> value) {
    final provider = value['provider'];
    if (provider is! Map) throw const FormatException('Invalid status');
    final configured = provider['configured'];
    if (configured is! bool) throw const FormatException('Invalid status');
    final metricValues = value['metrics'];
    if (metricValues is! Map) throw const FormatException('Invalid status');
    final periodDays = _readVersion(metricValues['periodDays']);
    final requests = _readVersion(metricValues['requests']);
    final successes = _readVersion(metricValues['successes']);
    final errors = _readVersion(metricValues['errors']);
    final limitHits = _readVersion(metricValues['limitHits']);
    if ([periodDays, requests, successes, errors, limitHits].contains(null)) {
      throw const FormatException('Invalid status');
    }

    final history = value['rotationHistory'];
    return AiAdminStatus(
      providerName: provider['name'] is String
          ? provider['name'] as String
          : 'inference.dahl.global',
      configured: configured,
      activeVersion: _readVersion(provider['activeVersion']),
      rotatedAt: _readDate(provider['rotatedAt']),
      connectivity: provider['connectivity'] is String
          ? provider['connectivity'] as String
          : 'not_checked',
      rotationHistory: history is List
          ? history
              .map(AiKeyRotation.fromValue)
              .whereType<AiKeyRotation>()
              .toList()
          : const [],
      metrics: AiAdminMetrics(
        periodDays: periodDays!,
        requests: requests!,
        successes: successes!,
        errors: errors!,
        limitHits: limitHits!,
      ),
    );
  }
}

class AiAdminMetrics {
  const AiAdminMetrics({
    required this.periodDays,
    required this.requests,
    required this.successes,
    required this.errors,
    required this.limitHits,
  });

  final int periodDays;
  final int requests;
  final int successes;
  final int errors;
  final int limitHits;
}

class AiKeyRotation {
  const AiKeyRotation({required this.version, required this.rotatedAt});

  final int version;
  final DateTime? rotatedAt;

  static AiKeyRotation? fromValue(Object? value) {
    if (value is! Map) return null;
    final version = _readVersion(value['version']);
    if (version == null) return null;
    return AiKeyRotation(
      version: version,
      rotatedAt: _readDate(value['rotatedAt']),
    );
  }
}

class AiKeyRotationResult {
  const AiKeyRotationResult({required this.version, required this.rotatedAt});

  final int version;
  final DateTime rotatedAt;
}

int? _readVersion(Object? value) {
  if (value is int && value >= 0) return value;
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  return null;
}

DateTime? _readDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

class AiAdminService {
  AiAdminService({EdgeInvoker? invoker})
      : _invoker = invoker ?? supabaseEdgeInvoke;

  final EdgeInvoker _invoker;

  Future<AiAdminStatus> loadStatus() async {
    final response = await _invoker('ai-admin', {'action': 'status'});
    return AiAdminStatus.fromMap(response);
  }

  Future<AiKeyRotationResult> rotateProviderKey(String providerKey) async {
    final response = await _invoker('ai-admin', {
      'action': 'rotate',
      'providerKey': providerKey,
    });
    final version = _readVersion(response['version']);
    final rotatedAt = _readDate(response['rotatedAt']);
    if (response['rotated'] != true || version == null || rotatedAt == null) {
      throw const FormatException('Invalid rotation response');
    }
    return AiKeyRotationResult(version: version, rotatedAt: rotatedAt);
  }
}
