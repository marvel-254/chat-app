import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stubs the audioplayers platform channels so widget tests mounting
/// `ResponsiveAppShell` / `MusicMiniPlayer` do not invoke unmocked audio
/// plugin platform calls.
void mockAudioPlugin() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const mainChannel = MethodChannel('xyz.luan/audioplayers');
  messenger.setMockMethodCallHandler(mainChannel, (call) async {
    if (call.method == 'create') {
      final args = call.arguments as Map<dynamic, dynamic>?;
      final playerId = args?['playerId'] as String?;
      if (playerId != null) {
        messenger.setMockMethodCallHandler(
          MethodChannel('xyz.luan/audioplayers/events/$playerId'),
          (call) async => null,
        );
      }
    }
    return null;
  });
  messenger.setMockMethodCallHandler(
    const MethodChannel('xyz.luan/audioplayers.global'),
    (call) async => null,
  );
}
