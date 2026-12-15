import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/player/presentation/widgets/player_discovery.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';

/// Where the player's links to more messages go: its series, its speaker,
/// its topic. Each closes the player and opens Messages filtered to that one
/// thing (any earlier filter is cleared; the list goes back to page 1).
class PlayerExplore {
  const PlayerExplore({
    required this.context,
    required this.ref,
    required this.sermon,
  });

  /// The player's own context: closing pops its route.
  final BuildContext context;
  final WidgetRef ref;

  /// The message on screen.
  final Sermon sermon;

  String get _series => sermon.series?.trim() ?? '';

  /// Closes the player and opens Messages filtered by [apply] alone.
  void openMessages(void Function(WidgetRef ref) apply) {
    ref.read(selectedCategoryProvider.notifier).state = 'All';
    ref.read(selectedSeriesProvider.notifier).state = null;
    ref.read(selectedSpeakerProvider.notifier).state = null;
    ref.read(selectedArchiveYearProvider.notifier).state = null;
    apply(ref);
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go('/messages');
  }

  /// Opens the message's series; null when it has none.
  VoidCallback? series() {
    final series = _series;
    if (series.isEmpty) return null;
    return () => openMessages(
      (ref) => ref.read(selectedSeriesProvider.notifier).state = series,
    );
  }

  /// "Explore" tiles: its series, its speaker, its topic.
  List<ExploreTile> tiles() {
    final series = _series;
    final speaker = sermon.speaker.trim();
    final topic = sermonTopic(sermon);
    return [
      if (series.isNotEmpty)
        (id: 'series', label: 'More from $series', onTap: this.series()!),
      if (speaker.isNotEmpty)
        (
          id: 'speaker',
          label: 'More from $speaker',
          onTap: () => openMessages(
            (ref) => ref.read(selectedSpeakerProvider.notifier).state = speaker,
          ),
        ),
      if (topic.isNotEmpty && topic != 'All')
        (
          id: 'topic',
          label: topic,
          onTap: () => openMessages(
            (ref) => ref.read(selectedCategoryProvider.notifier).state = topic,
          ),
        ),
    ];
  }

  /// Opens the series or topic a player label names: Messages filtered to
  /// that series, else to the message's topic. Null when it names neither.
  VoidCallback? collection(String label) {
    final series = _series;
    if (series.isNotEmpty && label == series) return this.series();
    final topic = sermonTopic(sermon);
    if (label.isEmpty || topic.isEmpty || topic == 'All') return null;
    return () => openMessages(
      (ref) => ref.read(selectedCategoryProvider.notifier).state = topic,
    );
  }
}
