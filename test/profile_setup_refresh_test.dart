import 'dart:async';
import 'dart:convert';

import 'package:bro_chat/services/profile_setup.dart';
import 'package:bro_chat/services/supabase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _uid = 'user-1';

Map<String, dynamic> _profile({String username = 'brian'}) => {
      'id': _uid,
      'username': username,
      'avatar_url': 'https://example.com/photo.jpg',
      'created_at': '2026-01-01T00:00:00.000Z',
      'updated_at': '2026-01-01T00:00:00.000Z',
      'avatar_config': null,
    };

http.Response _json(Object? value, [int status = 200]) => http.Response(
      jsonEncode(value),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _authResponse() => {
      'access_token': 'test-access-token',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000,
      'refresh_token': 'test-refresh-token',
      'user': {
        'id': _uid,
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'user@example.com',
        'created_at': '2026-01-01T00:00:00.000Z',
        'updated_at': '2026-01-01T00:00:00.000Z',
        'app_metadata': {},
        'user_metadata': {},
      },
    };

void main() {
  late Completer<void> firstProfileStarted;
  late Completer<http.Response> firstProfileResponse;
  late int profileRequests;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    firstProfileStarted = Completer<void>();
    firstProfileResponse = Completer<http.Response>();
    profileRequests = 0;

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/v1/token')) {
        return _json(_authResponse());
      }
      if (request.url.path.contains('/visible_profiles')) {
        profileRequests += 1;
        if (profileRequests == 1) {
          if (!firstProfileStarted.isCompleted) {
            firstProfileStarted.complete();
          }
          return firstProfileResponse.future;
        }
        // A photo makes the profile complete without a second avatar RPC.
        return _json(_profile());
      }
      return _json({'message': 'unexpected test request'}, 500);
    });

    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'test-anon-key',
      httpClient: client,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        persistSession: false,
      ),
    );
    await Supa.client.auth.signInWithPassword(
      email: 'user@example.com',
      password: 'test-password',
    );
  });

  setUp(() => resetProfileSetupStatusForTests());

  test('a superseded profile read follows the newest result', () async {
    final oldResult = refreshProfileSetupStatus();
    await firstProfileStarted.future;

    final newResult = refreshProfileSetupStatus(force: true);
    expect(await newResult, isFalse);

    // This older response would require setup if it were allowed to win.
    firstProfileResponse.complete(_json(_profile(username: ' ')));
    expect(await oldResult, isFalse);
    expect(profileSetupRequired.value, isFalse);
  });
}
