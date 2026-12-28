import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';
import '../../providers/friends_providers.dart';
import '../friend_routes.dart';

/// Opens the OS share sheet with an invite. A provider so tests can stand in
/// for the platform.
final friendInviteShareProvider = Provider<Future<void> Function(String text)>(
  (ref) =>
      (text) => SharePlus.instance.share(ShareParams(text: text)),
);

/// A friend's invite link brought the member here: send them a request.
Future<void> showInviteSheet(BuildContext context, {required String code}) =>
    showKBottomSheet<void>(
      context: context,
      title: 'Add your friend',
      builder: (_) => InviteSheet(code: code),
    );

/// "A friend invited you": one button sends them a friend request.
class InviteSheet extends ConsumerStatefulWidget {
  const InviteSheet({super.key, required this.code});

  final String code;

  @override
  ConsumerState<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<InviteSheet> {
  bool _sending = false;
  String? _status;
  bool _done = false;

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      final result = await ref
          .read(friendsRepositoryProvider)
          .sendRequest(widget.code);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _done = result != AddFriendResult.notFound;
        _status = switch (result) {
          AddFriendResult.sent =>
            'Request sent. You will be friends once '
                'they accept.',
          AddFriendResult.accepted => 'You are now friends',
          AddFriendResult.already =>
            'You are already friends, or a request '
                'is waiting',
          AddFriendResult.self => 'That is your own invite link',
          AddFriendResult.notFound =>
            'This invite link no longer works. Ask '
                'your friend for a new one.',
        };
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _status = ApiError.describe(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final status = _status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'A friend invited you to read the Bible together on Kharis.',
          style: KharisText.body.copyWith(color: k.muted),
        ),
        const SizedBox(height: KSpace.x3),
        if (!_done)
          KButton(
            key: const Key('invite-send'),
            label: 'Send friend request',
            icon: KIcons.plus,
            expand: true,
            loading: _sending,
            onPressed: _send,
          )
        else
          KButton(
            key: const Key('invite-done'),
            label: 'Done',
            expand: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        if (status != null) ...[
          const SizedBox(height: KSpace.md),
          Semantics(
            liveRegion: true,
            child: Text(
              status,
              key: const Key('invite-status'),
              style: KharisText.caption.copyWith(color: k.muted),
            ),
          ),
        ],
      ],
    );
  }
}

/// "Invite friends": the member's invite link, to share or copy. Anyone who
/// opens it can send them a friend request; without the app, the link takes
/// them to the App Store or Google Play first.
class InviteFriendsCard extends ConsumerStatefulWidget {
  const InviteFriendsCard({super.key});

  @override
  ConsumerState<InviteFriendsCard> createState() => _InviteFriendsCardState();
}

class _InviteFriendsCardState extends ConsumerState<InviteFriendsCard> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final code = ref.watch(friendsRepositoryProvider).myCode;
    final link = code.isEmpty ? null : friendInviteLink(code);
    return KCard(
      key: const Key('friends-invite-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Invite friends',
            style: KharisText.itemTitle.copyWith(color: k.text),
          ),
          const SizedBox(height: KSpace.xs),
          Text(
            'Send your link by text, WhatsApp or any app. Whoever opens it can '
            'add you as a friend.',
            style: KharisText.meta.copyWith(color: k.muted),
          ),
          const SizedBox(height: KSpace.x3),
          Wrap(
            spacing: KSpace.md,
            runSpacing: KSpace.md,
            children: [
              KButton(
                key: const Key('friends-invite-share'),
                label: 'Share invite link',
                icon: KIcons.share,
                onPressed: link == null
                    ? null
                    : () => unawaited(
                        ref.read(friendInviteShareProvider)(
                          friendInviteText(code),
                        ),
                      ),
              ),
              KButton(
                key: const Key('friends-invite-copy'),
                label: _copied ? 'Copied' : 'Copy link',
                icon: _copied ? KIcons.check : KIcons.copy,
                variant: KButtonVariant.outline,
                onPressed: link == null
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: '$link'));
                        if (mounted) setState(() => _copied = true);
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
