import 'package:bro_chat/models/call_exception.dart';
import 'package:bro_chat/services/livekit_calls.dart';
import 'package:bro_chat/services/calls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LiveKitCalls.enableInitialMedia', () {
    test(
        'camera failure keeps microphone connected and reports audio-only fallback',
        () async {
      var micCalls = 0;
      var cameraCalls = 0;
      final outcome = await LiveKitCalls.enableInitialMedia(
        video: true,
        enableMicrophone: () async => micCalls++,
        enableCamera: () async {
          cameraCalls++;
          throw Exception('NotAllowedError');
        },
      );

      expect(micCalls, 1);
      expect(cameraCalls, 1);
      expect(outcome.usable, isTrue);
      expect(outcome.audioFailure, isNull);
      expect(outcome.cameraFailure?.kind.name, 'permissionDenied');
      expect(outcome.cameraAvailable, isFalse);
      expect(outcome.warning, contains('audio only'));
      expect(outcome.warning, contains('camera'));
      expect(outcome.warning, isNot(contains('camera and microphone')));
    });

    test('microphone failure aborts before requesting camera', () async {
      var cameraCalls = 0;
      final outcome = await LiveKitCalls.enableInitialMedia(
        video: true,
        enableMicrophone: () async => throw Exception('NotAllowedError'),
        enableCamera: () async => cameraCalls++,
      );

      expect(cameraCalls, 0);
      expect(outcome.usable, isFalse);
      expect(outcome.audioFailure?.kind.name, 'permissionDenied');
      expect(outcome.audioFailure?.message, contains('microphone'));
    });

    test('audio-only calls never touch the camera', () async {
      var micCalls = 0;
      var cameraCalls = 0;
      final outcome = await LiveKitCalls.enableInitialMedia(
        video: false,
        enableMicrophone: () async => micCalls++,
        enableCamera: () async => cameraCalls++,
      );

      expect(micCalls, 1);
      expect(cameraCalls, 0);
      expect(outcome.usable, isTrue);
      expect(outcome.cameraAvailable, isTrue);
      expect(outcome.warning, isNull);
    });

    test('camera permission denial keeps the audio-only fallback', () async {
      final outcome = await LiveKitCalls.enableInitialMedia(
        video: true,
        enableMicrophone: () async {},
        enableCamera: () => LiveKitCalls.ensurePermissionGranted(
          label: 'Camera',
          request: () async => false,
        ),
      );

      expect(outcome.usable, isTrue);
      expect(outcome.cameraAvailable, isFalse);
      expect(outcome.cameraFailure?.kind.name, 'permissionDenied');
      expect(outcome.warning, contains('audio only'));
    });

    test('granted permission completes after one request', () async {
      var requests = 0;
      await LiveKitCalls.ensurePermissionGranted(
        label: 'Microphone',
        request: () async {
          requests++;
          return true;
        },
      );
      expect(requests, 1);
    });
  });

  test('incoming dialog answer route requests a one-tap accept', () {
    final route =
        Calls.route('conversation', 'call-id', true, false, autoAccept: true);
    expect(route, contains('autoAccept=true'));
    expect(Calls.route('conversation', 'call-id', true, false),
        isNot(contains('autoAccept')));
    expect(const CallException('x', code: 'LK_MEDIA').message, 'x');
  });
}
