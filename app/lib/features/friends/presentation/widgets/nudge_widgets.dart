import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';
import '../../data/nudges.dart';
import '../../providers/nudges_providers.dart';

/// A friend's day on their page: today's reading and the latest message,
/// done or not, and Nudge while something is left and they have not had a
/// nudge today. Nothing for a friend who does not share their progress or
/// take nudges.
class FriendTodayCard extends ConsumerWidget {
  const FriendTodayCard({super.key, required this.friend});

  final Friend friend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(friendProgressProvider).valueOrNull?[friend.id];
    if (progress == null) return const SizedBox.shrink();
    final k = context.k;

    Widget line(String label, bool done, Key key) => Row(
      key: key,
      children: [
        KIcon(
          done ? KIcons.check : KIcons.close,
          color: done ? k.primaryText : k.muted,
        ),
        const SizedBox(width: KSpace.md),
        Expanded(
          child: Text(label, style: KharisText.body.copyWith(color: k.text)),
        ),
      ],
    );

    return KCard(
      key: const Key('friend-today'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const KOverline('Today'),
          const SizedBox(height: KSpace.md),
          line(
            progress.read
                ? "Read today's passage"
                : "Hasn't read today's passage",
            progress.read,
            const Key('friend-today-read'),
          ),
          const SizedBox(height: KSpace.xs),
          line(
            progress.listened
                ? 'Listened to the latest message'
                : "Hasn't listened to the latest message",
            progress.listened,
            const Key('friend-today-listened'),
          ),
          if (progress.canNudge) ...[
            const SizedBox(height: KSpace.x3),
            KButton(
              key: const Key('friend-nudge'),
              label: 'Nudge ${friend.firstName}',
              icon: KIcons.bell,
              variant: KButtonVariant.tonal,
              expand: true,
              onPressed: () => unawaited(
                showNudgeSheet(context, friend: friend, progress: progress),
              ),
            ),
          ] else if (progress.nudgedByMe) ...[
            const SizedBox(height: KSpace.md),
            Text(
              'You nudged ${friend.firstName} today.',
              key: const Key('friend-nudged'),
              style: KharisText.caption.copyWith(color: k.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Picks what the nudge says: only what is left for them today.
Future<void> showNudgeSheet(
  BuildContext context, {
  required Friend friend,
  required FriendProgress progress,
}) => showKBottomSheet<void>(
  context: context,
  title: 'Nudge ${friend.firstName}',
  builder: (_) => _NudgeSheet(friend: friend, progress: progress),
);

class _NudgeSheet extends ConsumerStatefulWidget {
  const _NudgeSheet({required this.friend, required this.progress});

  final Friend friend;
  final FriendProgress progress;

  @override
  ConsumerState<_NudgeSheet> createState() => _NudgeSheetState();
}

class _NudgeSheetState extends ConsumerState<_NudgeSheet> {
  String? _sending;
  String? _error;

  Future<void> _send(NudgePreset preset) async {
    setState(() {
      _sending = preset.id;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(friendProgressProvider.notifier)
          .nudge(widget.friend.id, preset.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Nudged ${widget.friend.firstName}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = null;
        _error = ApiError.describe(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final options =
        ref.watch(nudgeOptionsProvider).valueOrNull?.presets ?? kNudgePresets;
    final presets = presetsFor(
      options,
      read: widget.progress.read,
      listened: widget.progress.listened,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${widget.friend.firstName} gets one nudge a day, between 8am and '
          '9pm where they are. Sent later, it waits for the morning.',
          style: KharisText.body.copyWith(color: k.muted),
        ),
        const SizedBox(height: KSpace.x3),
        for (final preset in presets) ...[
          KOptionCard(
            key: Key('nudge-preset-${preset.id}'),
            title: preset.text,
            selected: _sending == preset.id,
            onTap: _sending == null ? () => unawaited(_send(preset)) : null,
          ),
          const SizedBox(height: KSpace.md),
        ],
        if (_error != null)
          Text(
            _error!,
            key: const Key('nudge-error'),
            style: KharisText.caption.copyWith(color: k.muted),
          ),
      ],
    );
  }
}
