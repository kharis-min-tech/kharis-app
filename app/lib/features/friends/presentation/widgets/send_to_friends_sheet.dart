import 'dart:math' as math;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';
import '../../providers/friends_providers.dart';
import '../friend_routes.dart';

/// Opens the sheet that sends [draft] (a verse, a plan invitation or a
/// message) to the friends the member picks, with a note if they like.
/// [preselected] starts ticked. Says how many it went to once sent.
Future<void> showSendToFriendsSheet(
  BuildContext context, {
  required ShareDraft draft,
  Set<String> preselected = const {},
}) async {
  final sent = await showKBottomSheet<int>(
    context: context,
    title: switch (draft.kind) {
      ShareKind.plan => 'Invite friends',
      _ => 'Send to friends',
    },
    builder: (_) => SendToFriendsSheet(draft: draft, preselected: preselected),
  );
  if (sent == null || sent == 0 || !context.mounted) return;
  if (sent == _addFriends) {
    unawaited(context.push(kFriendsPath));
    return;
  }
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(sent == 1 ? 'Sent to 1 friend' : 'Sent to $sent friends'),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// What the sheet returns when the member chose to add friends first.
const int _addFriends = -1;

/// What is being sent, the member's friends to tick, a note and Send. With
/// no friends yet, a way to Friends instead.
class SendToFriendsSheet extends ConsumerStatefulWidget {
  const SendToFriendsSheet({
    super.key,
    required this.draft,
    this.preselected = const {},
  });

  final ShareDraft draft;
  final Set<String> preselected;

  @override
  ConsumerState<SendToFriendsSheet> createState() => _SendToFriendsSheetState();
}

class _SendToFriendsSheetState extends ConsumerState<SendToFriendsSheet> {
  late final Set<String> _picked = {...widget.preselected};
  final _note = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    await ref
        .read(friendsRepositoryProvider)
        .share(_picked, widget.draft.withNote(_note.text));
    if (mounted) Navigator.of(context).pop(_picked.length);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final friends = ref.watch(friendsProvider);
    final draft = widget.draft;

    if (friends.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Add a friend first, then you can send them verses, plans and '
            'messages.',
            style: KharisText.body.copyWith(color: k.muted),
          ),
          const SizedBox(height: KSpace.x3),
          KButton(
            key: const Key('send-friends-add'),
            label: 'Add friends',
            icon: KIcons.users,
            expand: true,
            onPressed: () => Navigator.of(context).pop(_addFriends),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.only(
        // The keyboard inset can read below zero mid-animation on iOS.
        bottom: math.max(0, MediaQuery.viewInsetsOf(context).bottom),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (draft.title != null)
            Text(
              draft.title!,
              key: const Key('send-friends-subject'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: KharisText.title.copyWith(color: k.text),
            ),
          if (draft.kind == ShareKind.verse && draft.body != null) ...[
            const SizedBox(height: KSpace.xs),
            Text(
              draft.body!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: KharisText.meta.copyWith(color: k.muted),
            ),
          ],
          const SizedBox(height: KSpace.x3),
          KListGroup(
            children: [
              for (final f in friends)
                _PickRow(
                  key: Key('send-friends-${f.id}'),
                  friend: f,
                  picked: _picked.contains(f.id),
                  onChanged: (on) => setState(
                    () => on ? _picked.add(f.id) : _picked.remove(f.id),
                  ),
                ),
            ],
          ),
          const SizedBox(height: KSpace.x3),
          KTextField(
            key: const Key('send-friends-note'),
            label: 'Add a note (optional)',
            hint: draft.kind == ShareKind.plan
                ? 'Want to read this with me?'
                : 'Thought of you when I read this',
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            maxLines: 3,
          ),
          const SizedBox(height: KSpace.x3),
          KButton(
            key: const Key('send-friends-send'),
            label: _picked.isEmpty
                ? 'Choose friends'
                : draft.kind == ShareKind.plan
                ? 'Invite ${_picked.length}'
                : 'Send to ${_picked.length}',
            icon: KIcons.send,
            size: KButtonSize.cta,
            expand: true,
            loading: _sending,
            onPressed: _picked.isEmpty ? null : _send,
          ),
        ],
      ),
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    super.key,
    required this.friend,
    required this.picked,
    required this.onChanged,
  });

  final Friend friend;
  final bool picked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      checked: picked,
      child: KListRow(
        title: friend.name,
        meta: friend.campus,
        leading: KAvatar(initial: friend.initial, imageUrl: friend.imageUrl),
        trailing: KIcon(
          picked ? KIcons.check : KIcons.plus,
          size: KSize.iconMd,
          color: picked ? k.primaryText : k.muted,
        ),
        onTap: () => onChanged(!picked),
      ),
    );
  }
}
