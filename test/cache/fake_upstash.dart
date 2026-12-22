import 'dart:convert';

import 'package:bro_chat/services/cache/cache_core.dart';

/// In-memory fake of the Upstash REST surface for tests.
class FakeUpstashTransport implements CacheTransport {
  final Map<String, String> _store = {};

  /// When true, every command fails as if Redis were down.
  bool fail = false;

  /// Records issued commands for assertions.
  final List<List<Object?>> commands = [];

  int get size => _store.length;

@override
  Future<Object?> send(List<Object?> command) async {
    // A pipeline is a list of command arrays.
    if (command.isNotEmpty && command.every((c) => c is List)) {
      final results = <Object?>[];
      for (final c in command.cast<List<Object?>>()) {
        results.add(await send(c));
      }
      return results;
    }
    commands.add(command);
    if (fail) throw const CacheException('upstash unavailable (fake)');
    final op = command.first as String;
    final args = command.sublist(1).cast<Object?>();
    switch (op) {
      case 'GET':
        final key = args.first as String;
        return _store.containsKey(key) ? _store[key] : null;
      case 'SET':
        final key = args.first as String;
        final value = args[1] as String;
        _store[key] = value;
        return 'OK';
      case 'DEL':
        var removed = 0;
        for (final a in args) {
          final k = a as String;
          if (_store.remove(k) != null) removed++;
        }
        return removed;
      case 'EXISTS':
        return _store.containsKey(args.first as String) ? 1 : 0;
      case 'INCR':
        final key = args.first as String;
        final next = int.parse((_store[key] ?? '0')) + 1;
        _store[key] = '$next';
        return next;
      case 'EXPIRE':
        // TTL not modeled in the fake; existence preserved.
        return 1;
      default:
        throw CacheException('unexpected fake command $op');
    }
  }

  /// Handles an Upstash REST pipeline (a list of commands), returning a list
  /// of per-command results. Used to model the pipelined INCR+EXPIRE.
  Future<List<Object?>> pipeline(List<List<Object?>> commands) async {
    final results = <Object?>[];
    for (final c in commands) {
      results.add(await send(c));
    }
    return results;
  }

  String? raw(String key) => _store[key];

  List<Object?> get lastCommand => commands.last;
}

/// Builds an Upstash-style JSON response body for a command result (used when
/// testing the real transport's envelope parsing).
String upstashEnvelope(Object? result) => jsonEncode({'result': result});