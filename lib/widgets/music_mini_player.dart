import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../services/music/music_player_controller.dart';
import '../../models/music_track.dart';

/// Persistent music mini-player that appears above the bottom navigation
/// when music is playing.
class MusicMiniPlayer extends StatelessWidget {
  const MusicMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicTrack?>(
      valueListenable: MusicPlayerController.instance.current,
      builder: (context, track, _) {
        if (track == null) return const SizedBox.shrink();

        return ValueListenableBuilder<PlayerState>(
          valueListenable: MusicPlayerController.instance.state,
          builder: (context, playback, _) {
            final isPlaying = playback == PlayerState.playing;

            return Material(
              color: Colors.transparent,
              child: Container(
                height: 64,
                decoration: BoxDecoration(
                  color: app_colors.surface,
                  border: Border(
                    top: BorderSide(
                      color: app_colors.border.withValues(alpha: 0.3),
                      width: 1,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 8,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: InkWell(
                    onTap: () => context.push('/music'),
                    borderRadius: BorderRadius.zero,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          // Track artwork
                          if (track.artworkUrl != null)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                track.artworkUrl!,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _defaultArtwork(),
                              ),
                            )
                          else
                            _defaultArtwork(),

                          const SizedBox(width: 12),

                          // Track info
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: app_colors.text,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (track.artistName.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    track.artistName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: app_colors.muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // Play/Pause button
                          IconButton(
                            icon: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: app_colors.volt,
                              size: 24,
                            ),
                            onPressed: () {
                              unawaited(MusicPlayerController.instance.togglePlay());
                            },
                            tooltip: isPlaying ? 'Pause' : 'Play',
                          ),

                          // Next button
                          IconButton(
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: app_colors.text,
                              size: 24,
                            ),
                            onPressed: () =>
                                unawaited(MusicPlayerController.instance.next()),
                            tooltip: 'Next',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _defaultArtwork() => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: app_colors.volt.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(
          Icons.music_note_rounded,
          color: app_colors.volt,
          size: 24,
        ),
      );
}