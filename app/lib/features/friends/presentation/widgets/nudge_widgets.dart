import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';
import '../../data/nudges.dart';
import '../../providers/friends_providers.dart';
import '../../providers/nudges_providers.dart';

/// Nudges [friend] in one tap with the set phrase for what is left today,
/// and says so. Shared by their page and the Friends list.
Future<void> sendNudge(
  BuildContext context,
  WidgetRef ref, {
  required Friend friend,
  required FriendProgress progress,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final preset = nudgePresetFor(progress);
  if (preset == null) return;
  try {
    await ref.read(friendProgressProvider.notifier).nudge(friend.id, preset.id);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ref.read(friendsSampleDataProvider)
              ? 'Sample data: ${friend.firstName} was not really nudged'
              : 'Nudged ${friend.firstName}',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(ApiError.describe(error)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// A friend's day on their page: today's reading and the latest message,
/// done or not, and Nudge while something is left and they have not had a
/// nudge today. Nudge sends the set phrase at once. A friend who does not
/// share their progress or take nudges just says so.
class FriendTodayCard extends ConsumerStatefulWidget {
  const FriendTodayCard({super.key, required this.friend});

  final Friend friend;

  @override
  ConsumerState<FriendTodayCard> createState() => _FriendTodayCardState();
}

class _FriendTodayCardState extends ConsumerState<FriendTodayCard> {
  bool _sending = false;

  @override
  Widget build(BuildContext context) {
    final friend = widget.friend;
    final async = ref.watch(friendProgressProvider);
    final progress = async.valueOrNull?[friend.id];
    final k = context.k;
    if (progress == null) {
      if (!async.hasValue) return const SizedBox.shrink();
      return Text(
        "${friend.firstName} doesn't share their progress.",
        key: const Key('friend-today-private'),
        style: KharisText.caption.copyWith(color: k.muted),
      );
    }
    final preset = nudgePresetFor(progress);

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
          if (progress.canNudge && preset != null) ...[
            const SizedBox(height: KSpace.x3),
            KButton(
              key: const Key('friend-nudge'),
              label: 'Nudge ${friend.firstName}',
              icon: KIcons.bell,
              variant: KButtonVariant.tonal,
              expand: true,
              loading: _sending,
              onPressed: () async {
                setState(() => _sending = true);
                await sendNudge(
                  context,
                  ref,
                  friend: friend,
                  progress: progress,
                );
                if (mounted) setState(() => _sending = false);
              },
            ),
            const SizedBox(height: KSpace.xs),
            Text(
              'Sends “${preset.text}”',
              key: const Key('friend-nudge-phrase'),
              textAlign: TextAlign.center,
              style: KharisText.caption.copyWith(color: k.muted),
            ),
          ] else if (progress.nudgedByMe) ...[
            const SizedBox(height: KSpace.md),
            Text(
              'You nudged ${friend.firstName} today.',
              key: const Key('friend-nudged'),
              style: KharisText.caption.copyWith(color: k.muted),
            ),
          ] else if (!progress.read || !progress.listened) ...[
            const SizedBox(height: KSpace.md),
            Text(
              '${friend.firstName} has had a nudge today.',
              key: const Key('friend-nudged-already'),
              style: KharisText.caption.copyWith(color: k.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Mute nudges from Ade": their nudges stop reaching the member. They are
/// never told; on their side the nudge still looks sent.
class MuteNudgesRow extends ConsumerWidget {
  const MuteNudgesRow({super.key, required this.friend});

  final Friend friend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted =
        ref.watch(nudgeMutesProvider).valueOrNull?.contains(friend.id) ?? false;
    return KListGroup(
      children: [
        KListRow(
          key: const Key('friend-mute-nudges'),
          title: 'Mute nudges from ${friend.firstName}',
          meta: muted
              ? "You won't get their nudges. They aren't told."
              : "Stop their nudges. They won't be told.",
          trailing: KSwitch(
            value: muted,
            semanticLabel: 'Mute nudges from ${friend.firstName}',
            onChanged: (value) async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await ref
                    .read(nudgeMutesProvider.notifier)
                    .setMuted(friend.id, muted: value);
              } catch (error) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(ApiError.describe(error)),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
          ),
        ),
      ],
    );
  }
}
