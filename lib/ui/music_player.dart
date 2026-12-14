import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/music_track.dart';
import '../services/music/music_player_controller.dart';
import '../services/music/music_queue.dart';
import '../theme/app_colors.dart';

String formatDuration(Duration value) {
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

String providerLabel(String provider) => switch (provider) {
      'deezer' => 'Deezer',
      'itunes' => 'Apple Music',
      _ => 'Audius',
    };

/// A reusable animated artwork widget with optional "active" scale/fade.
class _AnimatedArtwork extends StatefulWidget {
  const _AnimatedArtwork({
    required this.url,
    required this.size,
    this.active = false,
  });

  final String? url;
  final double size;
  final bool active;

  @override
  State<_AnimatedArtwork> createState() => _AnimatedArtworkState();
}

class _AnimatedArtworkState extends State<_AnimatedArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final Animation<double> _scale = Tween<double>(begin: 1.0, end: 1.04)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
  late final Animation<double> _opacity = Tween<double>(begin: 1.0, end: 0.85)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

  @override
  void didUpdateWidget(covariant _AnimatedArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      if (widget.active) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => Transform.scale(
        scale: _scale.value,
        child: Opacity(
          opacity: _opacity.value,
          child: child,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: widget.url == null || widget.url!.isEmpty
              ? Container(
                  color: P.surfaceHigh,
                  child: Icon(Icons.music_note, color: P.muted, size: widget.size / 3),
                )
              : Image.network(
                  widget.url!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    color: P.surfaceHigh,
                    child: Icon(Icons.music_note, color: P.muted, size: widget.size / 3),
                  ),
                ),
        ),
      ),
    );
  }
}

class MusicArtwork extends StatelessWidget {
  const MusicArtwork({super.key, required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return _AnimatedArtwork(url: url, size: size, active: false);
  }
}

Future<void> openSource(BuildContext context, MusicTrack track) async {
  final uri = Uri.tryParse(track.canonicalUrl);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open source')),
      );
    }
  }
}

/// Persistent desktop player rail. It never scrolls away with the track list.
class NowPlayingPane extends StatelessWidget {
  const NowPlayingPane({
    super.key,
    required this.controller,
    required this.onShare,
    this.showQueueButton = true,
  });

  final MusicPlayerController controller;
  final ValueChanged<MusicTrack> onShare;
  final bool showQueueButton;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicTrack?>(
      valueListenable: controller.current,
      builder: (context, track, _) {
        if (track == null) return const _NoTrackState();
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: Container(
                    key: ValueKey(track.id),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: P.bg.withValues(alpha: 0.6),
                          blurRadius: 28,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: _AnimatedArtwork(
                      url: track.artworkUrl,
                      size: 300,
                      active: true,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Now Playing',
                style: TextStyle(
                  color: P.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 200),
                style: const TextStyle(
                  color: P.text,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
                child: Text(track.title),
              ),
              const SizedBox(height: 4),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 200),
                style: const TextStyle(color: P.muted, fontSize: 14),
                child: Text(track.artistName),
              ),
              if (track.genre != null && track.genre!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: P.surfaceHigh,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: P.border),
                    ),
                    child: Text(
                      track.genre!,
                      style: const TextStyle(color: P.muted, fontSize: 11),
                    ),
                  ),
                ),
              ],
              if (track.previewOnly)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: P.surfaceHigh,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: P.border),
                      ),
                      child: const Text(
                        '30s preview',
                        style: TextStyle(color: P.muted, fontSize: 11),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 22),
              _Progress(controller: controller),
              const SizedBox(height: 10),
              _Controls(controller: controller),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Send to Chat',
                    icon: const Icon(Icons.send, size: 20),
                    color: P.muted,
                    onPressed: () => onShare(track),
                  ),
                  IconButton(
                    tooltip: 'Open on ${providerLabel(track.provider)}',
                    icon: const Icon(Icons.open_in_new, size: 20),
                    color: P.muted,
                    onPressed: () => openSource(context, track),
                  ),
                  if (showQueueButton)
                    IconButton(
                      tooltip: 'Up next',
                      icon: const Icon(Icons.queue_music, size: 20),
                      color: P.muted,
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        backgroundColor: P.surface,
                        isScrollControlled: true,
                        builder: (_) => _UpNextSheet(
                          controller: controller,
                          onOpenTrack: (item) =>
                              unawaited(controller.play(item)),
                        ),
                      ),
                    ),
                ],
              ),
              ValueListenableBuilder<String?>(
                valueListenable: controller.error,
                builder: (context, message, _) {
                  if (message == null) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: P.surfaceHigh,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: P.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline,
                              color: P.muted, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              message,
                              style: const TextStyle(
                                  color: P.text, fontSize: 12),
                            ),
                          ),
                          TextButton(
                            onPressed: () => openSource(context, track),
                            child:
                                Text('Open on ${providerLabel(track.provider)}'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.controller});

  final MusicPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: controller.duration,
      builder: (context, total, _) {
        return ValueListenableBuilder<Duration>(
          valueListenable: controller.position,
          builder: (context, at, _) {
            final max = total.inMilliseconds.toDouble();
            final fraction = max > 0
                ? (at.inMilliseconds / max).clamp(0.0, 1.0)
                : 0.0;
            return Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: P.primary,
                    inactiveTrackColor: P.surfaceHigh,
                    thumbColor: P.primary,
                    overlayColor: P.primary.withValues(alpha: 0.12),
                  ),
                  child: Slider(
                    value: fraction.toDouble(),
                    onChanged: max > 0
                        ? (value) => unawaited(controller.seek(Duration(
                            milliseconds: (value * max).round(),
                          )))
                        : null,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(formatDuration(at),
                        style: const TextStyle(color: P.muted, fontSize: 11)),
                    Text(formatDuration(total),
                        style: const TextStyle(color: P.muted, fontSize: 11)),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.controller});

  final MusicPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlayerState>(
      valueListenable: controller.state,
      builder: (context, playback, _) {
        final playing = playback == PlayerState.playing;
        return ValueListenableBuilder<bool>(
          valueListenable: controller.shuffle,
          builder: (context, shuffled, _) {
            return ValueListenableBuilder<MusicRepeatMode>(
              valueListenable: controller.repeat,
              builder: (context, mode, _) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: 'Shuffle',
                      icon: const Icon(Icons.shuffle, size: 20),
                      color: shuffled ? P.primary : P.muted,
                      onPressed: controller.toggleShuffle,
                    ),
                    IconButton(
                      tooltip: 'Previous',
                      icon: const Icon(Icons.skip_previous, size: 26),
                      color: P.text,
                      onPressed: () => unawaited(controller.previous()),
                    ),
                    Container(
                      width: 58,
                      height: 58,
                      decoration: const BoxDecoration(
                        color: P.primary,
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        tooltip: playing ? 'Pause' : 'Play',
                        icon: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          transitionBuilder: (child, anim) =>
                              ScaleTransition(scale: anim, child: child),
                          child: Icon(
                            playing ? Icons.pause : Icons.play_arrow,
                            color: P.darkOnAccent,
                            size: 30,
                            key: ValueKey(playing),
                          ),
                        ),
                        onPressed: () => unawaited(controller.togglePlay()),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next',
                      icon: const Icon(Icons.skip_next, size: 26),
                      color: P.text,
                      onPressed: () => unawaited(controller.next()),
                    ),
                    IconButton(
                      tooltip: 'Repeat',
                      icon: Icon(
                        mode == MusicRepeatMode.one
                            ? Icons.repeat_one
                            : Icons.repeat,
                        size: 20,
                      ),
                      color: mode == MusicRepeatMode.off ? P.muted : P.primary,
                      onPressed: controller.cycleRepeat,
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _UpNextSheet extends StatelessWidget {
  const _UpNextSheet({
    required this.controller,
    required this.onOpenTrack,
  });

  final MusicPlayerController controller;
  final ValueChanged<MusicTrack> onOpenTrack;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Up next',
                      style:
                          TextStyle(color: P.text, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: P.muted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<List<MusicTrack>>(
              valueListenable: controller.queue,
              builder: (context, _, __) {
                final queue = controller.upcoming;
                if (queue.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            color: P.surfaceHigh,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: P.border),
                          ),
                          child: const Icon(Icons.queue_music,
                              color: P.muted, size: 40),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Nothing queued yet',
                          style: TextStyle(
                              color: P.text, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Tracks you play next will appear here',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: P.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  );
                }
                return Flexible(
                  child: ListView.builder(
                    itemCount: queue.length,
                    itemBuilder: (context, index) {
                      final track = queue[index];
                      return ListTile(
                        leading: MusicArtwork(url: track.artworkUrl, size: 42),
                        title: Text(track.title,
                            style: const TextStyle(color: P.text)),
                        subtitle: Text(track.artistName,
                            style: const TextStyle(color: P.muted)),
                        onTap: () {
                          onOpenTrack(track);
                          Navigator.of(context).pop();
                        },
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NoTrackState extends StatelessWidget {
  const _NoTrackState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                color: P.surfaceHigh,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: P.border),
              ),
              child: const Icon(Icons.album, color: P.muted, size: 64),
            ),
            const SizedBox(height: 20),
            const Text(
              'Nothing playing',
              style: TextStyle(color: P.text, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Pick a track to start listening',
              textAlign: TextAlign.center,
              style: TextStyle(color: P.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact player for phones and tablets. Tapping it opens the full sheet.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.controller,
    required this.onExpand,
  });

  final MusicPlayerController controller;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicTrack?>(
      valueListenable: controller.current,
      builder: (context, track, _) {
        if (track == null) return const SizedBox.shrink();
        return ValueListenableBuilder<Duration>(
          valueListenable: controller.duration,
          builder: (context, total, _) {
            return ValueListenableBuilder<Duration>(
              valueListenable: controller.position,
              builder: (context, at, _) {
                final max = total.inMilliseconds.toDouble();
                final fraction = max > 0
                    ? (at.inMilliseconds / max).clamp(0.0, 1.0)
                    : 0.0;
                return Container(
                  decoration: const BoxDecoration(
                    color: P.surface,
                    border: Border(top: BorderSide(color: P.border)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Progress bar with a visible scrubbing thumb.
                      SizedBox(
                        height: 14,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final usable = constraints.maxWidth;
                              final progress = fraction.clamp(0.0, 1.0);
                              final fillWidth = progress * usable;
                              final thumbLeft =
                                  (fillWidth - 3).clamp(0.0, usable - 6);
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Align(
                                    alignment: Alignment.center,
                                    child: Container(
                                      height: 3,
                                      decoration: BoxDecoration(
                                        color: P.surfaceHigh,
                                        borderRadius:
                                            BorderRadius.circular(99),
                                      ),
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Container(
                                      width: fillWidth,
                                      height: 3,
                                      decoration: BoxDecoration(
                                        color: P.primary,
                                        borderRadius:
                                            BorderRadius.circular(99),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: thumbLeft,
                                    top: (14 - 6) / 2,
                                    child: IgnorePointer(
                                      child: Container(
                                        width: 6,
                                        height: 6,
                                        decoration: const BoxDecoration(
                                          color: P.primary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      ListTile(
                        leading: MusicArtwork(url: track.artworkUrl, size: 48),
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: P.text, fontSize: 13),
                        ),
                        subtitle: Text(
                          track.artistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: P.muted, fontSize: 11),
                        ),
                        trailing: ValueListenableBuilder<PlayerState>(
                          valueListenable: controller.state,
                          builder: (context, playback, _) {
                            final playing = playback == PlayerState.playing;
                            return IconButton(
                              tooltip: playing ? 'Pause' : 'Play',
                              icon: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                transitionBuilder: (child, anim) =>
                                    ScaleTransition(
                                        scale: anim, child: child),
                                child: Icon(
                                  playing
                                      ? Icons.pause_circle_filled
                                      : Icons.play_circle_filled,
                                  color: P.primary,
                                  size: 36,
                                  key: ValueKey(playing),
                                ),
                              ),
                              onPressed: () =>
                                  unawaited(controller.togglePlay()),
                            );
                          },
                        ),
                        onTap: onExpand,
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Full player shown as a sheet on compact screens.
class FullPlayerSheet extends StatelessWidget {
  const FullPlayerSheet({
    super.key,
    required this.controller,
    required this.onShare,
  });

  final MusicPlayerController controller;
  final ValueChanged<MusicTrack> onShare;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: NowPlayingPane(
          controller: controller,
          onShare: onShare,
          showQueueButton: true,
        ),
      ),
    );
  }
}
