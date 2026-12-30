import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kharis_app/features/messages/presentation/message_list.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/presentation/playback_launcher.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/ui/components/components.dart';
import 'home_hero.dart' show heroDurationLabel, homeLatestCardProvider;

class LatestMessageCard extends ConsumerWidget {
  const LatestMessageCard({super.key, this.padding = EdgeInsets.zero});
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sermon = ref.watch(homeLatestCardProvider);
    if (sermon == null) return const SizedBox.shrink();
    final progress = ref.watch(listeningProgressProvider(sermon));
    final artwork = sermon.artworkUrl?.trim();
    final speaker = sermon.speaker.trim();
    final length = progress is InProgress && progress.remaining != null
        ? timeLeftLabel(progress.remaining!)
        : heroDurationLabel(sermon.duration);
    void open() => unawaited(startPlayback(context, ref, sermon));
    return Padding(
      key: const Key('home-latest-message'),
      padding: padding,
      child: KContinueListening(
        title: 'Latest Message',
        items: [
          KContinueItem(
            title: sermon.title,
            meta: [if (speaker.isNotEmpty) speaker, ?length].join(' · '),
            progress: progress is Finished
                ? 1
                : progress is InProgress
                ? progress.fraction ?? 0
                : 0,
            artwork: artwork == null || artwork.isEmpty
                ? null
                : CachedNetworkImageProvider(artwork),
            onTap: open,
            onPlay: open,
          ),
        ],
      ),
    );
  }
}
