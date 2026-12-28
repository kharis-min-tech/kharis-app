import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../providers/friends_notes.dart';
import '../../providers/friends_providers.dart';

/// Who sees the member's note [noteId]: every friend, or the friends they
/// tick. Nothing ticked keeps it private. [what] names it: "your notes on
/// Faith over fear", "your note on John 3:16".
Future<void> showNoteSharingSheet(
  BuildContext context, {
  required String noteId,
  required String what,
}) => showKBottomSheet<void>(
  context: context,
  title: 'Share with friends',
  builder: (_) => NoteSharingSheet(noteId: noteId, what: what),
);

class NoteSharingSheet extends ConsumerStatefulWidget {
  const NoteSharingSheet({super.key, required this.noteId, required this.what});

  final String noteId;
  final String what;

  @override
  ConsumerState<NoteSharingSheet> createState() => _NoteSharingSheetState();
}

class _NoteSharingSheetState extends ConsumerState<NoteSharingSheet> {
  bool? _all;
  Set<String>? _chosen;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(noteSharerProvider)(
        widget.noteId,
        all: _all ?? false,
        friendIds: _chosen ?? const {},
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = ApiError.describe(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final live = ref.watch(friendsModeProvider) == FriendsMode.live;
    final friends = ref.watch(friendsProvider);
    final current = ref.watch(noteSharingProvider(widget.noteId)).valueOrNull;
    final all = _all ?? current?.all ?? false;
    final chosen = _chosen ?? current?.friendIds ?? const <String>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Friends you share ${widget.what} with see it on the message and '
          'the verse, and in Friends. Stop sharing any time.',
          style: KharisText.body.copyWith(color: k.muted),
        ),
        if (!live) ...[
          const SizedBox(height: KSpace.md),
          Text(
            'Sample data: nothing is shared until Friends is live.',
            key: const Key('note-sharing-sample'),
            style: KharisText.caption.copyWith(color: k.highlightText),
          ),
        ],
        const SizedBox(height: KSpace.x3),
        KListGroup(
          children: [
            KListRow(
              key: const Key('note-sharing-all'),
              title: 'All friends',
              meta: 'Everyone you are friends with, now and later',
              trailing: KSwitch(
                value: all,
                semanticLabel: 'Share with all friends',
                onChanged: (value) => setState(() => _all = value),
              ),
            ),
          ],
        ),
        if (!all && friends.isNotEmpty) ...[
          const SizedBox(height: KSpace.x3),
          const KSectionHeader(title: 'Or choose friends'),
          KListGroup(
            key: const Key('note-sharing-friends'),
            children: [
              for (final f in friends)
                KListRow(
                  key: Key('note-sharing-friend-${f.id}'),
                  title: f.name,
                  leading: KAvatar(initial: f.initial, imageUrl: f.imageUrl),
                  trailing: Checkbox(
                    value: chosen.contains(f.id),
                    onChanged: (_) => setState(() {
                      final next = {...chosen};
                      next.contains(f.id) ? next.remove(f.id) : next.add(f.id);
                      _chosen = next;
                    }),
                  ),
                  onTap: () => setState(() {
                    final next = {...chosen};
                    next.contains(f.id) ? next.remove(f.id) : next.add(f.id);
                    _chosen = next;
                  }),
                ),
            ],
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: KSpace.md),
          Text(
            _error!,
            key: const Key('note-sharing-error'),
            style: KharisText.caption.copyWith(color: k.muted),
          ),
        ],
        const SizedBox(height: KSpace.x3),
        KButton(
          key: const Key('note-sharing-save'),
          label: all || chosen.isNotEmpty ? 'Share' : 'Keep private',
          expand: true,
          loading: _saving,
          onPressed: live ? () => unawaited(_save()) : null,
        ),
      ],
    );
  }
}
