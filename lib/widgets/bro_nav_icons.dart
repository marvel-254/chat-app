import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// BRO's primary navigation icon language.
///
/// The public [BroNavIconData]/[BroNavIcon] API is intentionally retained so
/// routes, badges, the sidebar, and the compact dock do not need to change.
/// Under the hood, every glyph is an official Phosphor [IconData] value and is
/// rendered by Flutter's native [Icon] widget.
abstract final class BroNavIcons {
  static const chats = BroNavIconData(PhosphorIconsRegular.chats);
  static const chatsFilled = BroNavIconData(PhosphorIconsFill.chats);
  static const groups = BroNavIconData(PhosphorIconsRegular.users);
  static const groupsFilled = BroNavIconData(PhosphorIconsFill.users);
  static const posts = BroNavIconData(PhosphorIconsRegular.newspaper);
  static const postsFilled = BroNavIconData(PhosphorIconsFill.newspaper);
  static const calls = BroNavIconData(PhosphorIconsRegular.phone);
  static const callsFilled = BroNavIconData(PhosphorIconsFill.phone);
  static const updates = BroNavIconData(PhosphorIconsRegular.broadcast);
  static const updatesFilled = BroNavIconData(PhosphorIconsFill.broadcast);
  static const notifications = BroNavIconData(PhosphorIconsRegular.bell);
  static const notificationsFilled = BroNavIconData(PhosphorIconsFill.bell);
  static const settings = BroNavIconData(PhosphorIconsRegular.slidersHorizontal);
  static const settingsFilled = BroNavIconData(PhosphorIconsFill.slidersHorizontal);
}

/// A lightweight compatibility handle for a Phosphor [IconData] value.
@immutable
class BroNavIconData {
  const BroNavIconData(this.icon);

  final IconData icon;

  @override
  bool operator ==(Object other) =>
      other is BroNavIconData && other.icon == icon;

  @override
  int get hashCode => icon.hashCode;
}

/// Renders a [BroNavIconData] with the native Flutter [Icon] widget.
class BroNavIcon extends StatelessWidget {
  const BroNavIcon(this.data, {super.key, this.size, this.color});

  final BroNavIconData data;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return Icon(
      data.icon,
      size: size ?? theme.size ?? 24,
      color: color ?? theme.color,
    );
  }
}
