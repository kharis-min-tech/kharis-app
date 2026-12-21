import 'dart:math' as math;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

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

/// Opens Add friends, with [code] filled in when an invite link brought the
/// member here.
Future<void> showAddFriendSheet(BuildContext context, {String? code}) =>
    showKBottomSheet<void>(
      context: context,
      title: 'Add friends',
      builder: (_) => AddFriendSheet(initialCode: code),
    );

/// The member's own code to share or copy, and a field for a friend's code.
class AddFriendSheet extends ConsumerStatefulWidget {
  const AddFriendSheet({super.key, this.initialCode});

  final String? initialCode;

  @override
  ConsumerState<AddFriendSheet> createState() => _AddFriendSheetState();
}

class _AddFriendSheetState extends ConsumerState<AddFriendSheet> {
  late final _code = TextEditingController(text: widget.initialCode);
  bool _sending = false;

  /// What just happened, read out and shown under the field.
  String? _status;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_code.text.trim().isEmpty) {
      setState(() => _status = "Enter your friend's code");
      return;
    }
    setState(() => _sending = true);
    final result = await ref
        .read(friendsRepositoryProvider)
        .sendRequest(_code.text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _status = switch (result) {
        AddFriendResult.sent => 'Request sent',
        AddFriendResult.accepted => 'You are now friends',
        AddFriendResult.already => 'You are already friends or have a request',
        AddFriendResult.self => 'That is your own code',
        AddFriendResult.notFound => 'No one has that code. Check and try again',
      };
      if (result == AddFriendResult.sent ||
          result == AddFriendResult.accepted) {
        _code.clear();
      }
    });
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) setState(() => _status = 'Code copied');
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final myCode = ref.watch(friendsRepositoryProvider).myCode;
    final status = _status;

    return SingleChildScrollView(
      padding: EdgeInsets.only(
        // The keyboard inset can read below zero mid-animation on iOS.
        bottom: math.max(0, MediaQuery.viewInsetsOf(context).bottom),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Friends see the plans you are on and can send you verses, plans '
            'and messages.',
            style: KharisText.body.copyWith(color: k.muted),
          ),
          const SizedBox(height: KSpace.x3),
          KCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const KOverline('Your code'),
                const SizedBox(height: KSpace.xs),
                SelectableText(
                  myCode,
                  key: const Key('add-friend-my-code'),
                  style: KharisText.headline.copyWith(color: k.text),
                ),
                const SizedBox(height: KSpace.md),
                Wrap(
                  spacing: KSpace.md,
                  runSpacing: KSpace.md,
                  children: [
                    KButton(
                      key: const Key('add-friend-invite'),
                      label: 'Invite',
                      icon: KIcons.share,
                      onPressed: () => unawaited(
                        ref.read(friendInviteShareProvider)(
                          friendInviteText(myCode),
                        ),
                      ),
                    ),
                    KButton(
                      key: const Key('add-friend-copy'),
                      label: 'Copy',
                      icon: KIcons.copy,
                      variant: KButtonVariant.outline,
                      onPressed: () => _copy(myCode),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: KSpace.x3),
          KTextField(
            key: const Key('add-friend-code'),
            label: "Friend's code",
            hint: 'KH-ABC123',
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.send,
            onFieldSubmitted: (_) => _send(),
          ),
          const SizedBox(height: KSpace.md),
          KButton(
            key: const Key('add-friend-send'),
            label: 'Send request',
            icon: KIcons.plus,
            expand: true,
            loading: _sending,
            onPressed: _send,
          ),
          if (status != null) ...[
            const SizedBox(height: KSpace.md),
            Semantics(
              liveRegion: true,
              child: Text(
                status,
                key: const Key('add-friend-status'),
                style: KharisText.caption.copyWith(color: k.muted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
