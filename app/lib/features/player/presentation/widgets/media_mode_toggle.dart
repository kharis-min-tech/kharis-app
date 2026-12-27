import 'package:flutter/material.dart';

import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../media_mode.dart';

/// The one-tap switch to the message's other medium, as a small pill beside
/// who preached it: **Watch** while listening, **Listen** while watching.
///
/// It replaced a full-width Audio | Video control: most people pick a medium
/// once, so the choice should not cost a whole row of the player. When the
/// message has no other medium there is nothing to offer and nothing shows.
class MediaModeToggle extends StatelessWidget {
  const MediaModeToggle({
    super.key,
    required this.sermon,
    required this.activeMode,
    required this.onSelect,
  });

  final Sermon sermon;
  final MediaMode activeMode;
  final ValueChanged<MediaMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final toVideo = activeMode == MediaMode.audio;
    final target = toVideo ? MediaMode.video : MediaMode.audio;
    final available = toVideo ? sermon.hasVideo : sermon.hasAudio;
    if (!available) return const SizedBox.shrink();
    return Semantics(
      button: true,
      label: toVideo ? 'Watch the video' : 'Listen to the audio',
      excludeSemantics: true,
      onTap: () => onSelect(target),
      child: KChip(
        key: Key('player-mode-${target.name}'),
        label: toVideo ? 'Watch' : 'Listen',
        leading: toVideo ? KIcons.video : KIcons.audio,
        onTap: () => onSelect(target),
      ),
    );
  }
}
