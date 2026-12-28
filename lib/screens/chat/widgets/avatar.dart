import 'package:flutter/material.dart';
import '../../../theme/app_colors.dart' as app_colors;
import '../../../models/avatar_config.dart';
import '../../../widgets/digital_avatar.dart';
import '../../../widgets/cached_image.dart';

class Avatar extends StatelessWidget {
  const Avatar(
      {super.key,
      required this.name,
      this.size = 44,
      this.url,
      this.showOnlineDot = false,
      this.digitalConfig});
  final String name;
  final double size;
  final String? url;
  final bool showOnlineDot;
  final AvatarConfig? digitalConfig;

  @override
  Widget build(BuildContext context) {
    final photo = url?.trim();
    final hasPhoto = photo != null && photo.isNotEmpty;
    // An enabled digital avatar is an explicit choice and takes precedence
    // over a photo. If neither exists, use a static illustrated fallback rather
    // than assigning a letter/initial as the user's profile picture.
    final useDigital = digitalConfig?.enabled == true || !hasPhoto;
    final digital = DigitalAvatar(
      config: digitalConfig?.enabled == true
          ? digitalConfig!
          : const AvatarConfig(enabled: true, animationsEnabled: false),
      size: size,
      interactive: false,
    );
    final avatar = Semantics(
      label: name.trim().isEmpty ? 'Profile avatar' : name,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [app_colors.bg, app_colors.surfaceHigh],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white24),
        ),
        child: useDigital
            ? digital
            : CachedImage(
                url: photo ?? '',
                width: size,
                height: size,
                fit: BoxFit.cover,
                placeholder: digital,
                errorWidget: digital,
              ),
      ),
    );

    if (!showOnlineDot) return avatar;

    // Dot size scales with avatar: ~22% of avatar diameter, min 8, max 14.
    final dotSize = (size * 0.22).clamp(8.0, 14.0);
    final borderWidth = (dotSize * 0.22).clamp(1.5, 2.5);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondary,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).colorScheme.surface,
                width: borderWidth,
              ),
              boxShadow: [
                BoxShadow(
                  color: Theme.of(context)
                      .colorScheme
                      .secondary
                      .withValues(alpha: 0.45),
                  blurRadius: 5,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
