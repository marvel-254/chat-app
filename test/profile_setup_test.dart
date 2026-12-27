import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/models/avatar_config.dart';
import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/services/profile_setup.dart';

Profile _profile({String username = 'brian', String? avatarUrl}) => Profile(
      id: 'user-1',
      username: username,
      avatarUrl: avatarUrl,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      photoVisibility: 'everyone',
      statusVisibility: 'everyone',
      aboutVisibility: 'everyone',
      readReceiptsEnabled: true,
    );

void main() {
  test('a missing profile requires setup', () {
    expect(profileNeedsSetup(null, const AvatarConfig()), isTrue);
  });

  test('a blank or invalid username requires setup even with a photo', () {
    expect(
      profileNeedsSetup(
        _profile(username: ' ', avatarUrl: 'https://example.com/photo.jpg'),
        const AvatarConfig(),
      ),
      isTrue,
    );
    expect(
      profileNeedsSetup(
        _profile(username: 'x', avatarUrl: 'https://example.com/photo.jpg'),
        const AvatarConfig(),
      ),
      isTrue,
    );
  });

  test('a username without a photo or enabled Digital Avatar requires setup', () {
    expect(
      profileNeedsSetup(_profile(), const AvatarConfig(enabled: false)),
      isTrue,
    );
  });

  test('an uploaded photo completes the avatar requirement', () {
    expect(
      profileNeedsSetup(
        _profile(avatarUrl: 'https://example.com/photo.jpg'),
        const AvatarConfig(enabled: false),
      ),
      isFalse,
    );
  });

  test('an enabled Digital Avatar completes the avatar requirement', () {
    expect(
      profileNeedsSetup(_profile(), const AvatarConfig(enabled: true)),
      isFalse,
    );
  });

  test('a disabled Digital Avatar does not replace the photo requirement', () {
    expect(
      profileNeedsSetup(_profile(), const AvatarConfig(enabled: false)),
      isTrue,
    );
  });
}
