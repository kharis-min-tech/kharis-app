import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;

import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The player's top bar once the transport has scrolled away (audio): the
/// message and who preached it, play/pause, and a thin progress line.
/// Tapping it returns to the full player.
class CompactPlayerBar extends ConsumerWidget {
  const CompactPlayerBar({
    super.key,
    required this.sermon,
    required this.onTap,
    required this.onRestart,
  });

  final Sermon sermon;
  final VoidCallback onTap;

  /// As [PlayerControls.onRestart].
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final service = ref.read(audioPlayerServiceProvider);
    final state = ref.watch(playerStateProvider).valueOrNull;
    // Idle counts as stopped: see PlayerControls.
    final playing =
        (state?.playing ?? false) &&
        state?.processingState != ProcessingState.completed &&
        state?.processingState != ProcessingState.idle;
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final duration = ref.watch(durationProvider).valueOrNull ?? Duration.zero;
    final progress = duration.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    return Material(
      key: const Key('player-compact-bar'),
      color: k.surface,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.gutter,
                KSpace.md,
                KSpace.md,
                KSpace.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sermon.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KharisText.itemTitle.copyWith(color: k.text),
                        ),
                        if (sermon.speaker.trim().isNotEmpty)
                          Text(
                            sermon.speaker,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KharisText.meta.copyWith(color: k.muted),
                          ),
                      ],
                    ),
                  ),
                  KIconButton(
                    key: const Key('player-compact-play'),
                    icon: playing ? KIcons.pause : KIcons.play,
                    label: playing ? 'Pause' : 'Play',
                    onPressed: () => playing
                        ? unawaited(service.pause())
                        : service.currentSermon == null
                        ? onRestart()
                        : unawaited(service.resume()),
                  ),
                ],
              ),
            ),
            ColoredBox(
              color: k.surface2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress,
                  child: ColoredBox(
                    color: k.primary,
                    child: const SizedBox(height: KSize.tabUnderline),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
