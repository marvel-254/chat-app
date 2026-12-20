// Web-only bridge for "Mark read" actions pressed in the service worker.
//
// The service worker posts { type: 'BRO_NOTIFICATION_MARK_READ', source_id,
// kind } to the open BRO window. This listens and hands the identifiers to
// Dart so the app can mark the matching persistent history event read. No
// message content is ever involved — only push identifiers.

// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:js' as js;

import 'package:supabase_flutter/supabase_flutter.dart';

/// Registers the web listener that drains service-worker mark-read actions.
/// Safe to call on all platforms; only does anything on web.
void registerWebNotificationActions() {
  void onMessage(html.Event event) {
    if (event is! html.MessageEvent) return;
    final data = event.data;
    if (data is! js.JsObject) return;
    final type = _str(data, 'type');
    if (type != 'BRO_NOTIFICATION_MARK_READ') return;
    final sourceId = _str(data, 'source_id');
    final kind = _str(data, 'kind');
    if (sourceId == null) return;
    unawaited(_markReadFromPush(sourceId, kind));
  }

  html.window.addEventListener('message', onMessage);
}

String? _str(js.JsObject obj, String name) {
  try {
    final value = obj[name];
    return value is String ? value : null;
  } catch (_) {
    return null;
  }
}

Future<void> _markReadFromPush(String sourceId, String? kind) async {
  try {
    // Match the most recent persistent history event for this push source and
    // mark it read. If none exists yet (e.g. the server-side record is still
    // in flight), the next center refresh will surface it.
    final rows = await Supabase.instance.client.rpc('list_bro_notifications',
        params: {
      'p_limit': 50,
    });
    final list = (rows as List?) ?? const <Object?>[];
    for (final row in list) {
      if (row is! Map) continue;
      final matchSource = row['source_id']?.toString();
      final matchKind = row['kind']?.toString();
      if (matchSource != sourceId) continue;
      if (kind != null && matchKind != null && matchKind != kind) continue;
      final eventId = row['id']?.toString();
      if (eventId == null) continue;
      await Supabase.instance.client.rpc('read_bro_notification', params: {
        'p_event_id': eventId,
      });
      return;
    }
  } catch (_) {
    // Best-effort; never block on a failed mark-read.
  }
}