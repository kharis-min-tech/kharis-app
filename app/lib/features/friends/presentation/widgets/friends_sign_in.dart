import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/ui/components/components.dart';

/// Why Friends needs an account, and the way to one: Create an account and
/// Log in. On the Friends screen for a guest, and in [showFriendsSignIn].
class FriendsSignInPrompt extends StatelessWidget {
  const FriendsSignInPrompt({super.key, this.invited = false, this.onGo});

  /// They came from a friend's invite link.
  final bool invited;

  /// Called before going to sign-up or sign-in (a sheet closes itself).
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    void go(String path) {
      onGo?.call();
      context.push(path);
    }

    return Column(
      key: const Key('friends-sign-in'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          invited
              ? 'Create an account or log in to accept your friend’s '
                    'invite. We will add them as soon as you are in.'
              : 'Create an account or log in to add friends, see how they '
                    'are getting on with the Bible and share notes.',
          style: KharisText.body.copyWith(color: k.muted),
        ),
        const SizedBox(height: KSpace.x3),
        KButton(
          key: const Key('friends-create-account'),
          label: 'Create an account',
          expand: true,
          onPressed: () => go('/register'),
        ),
        const SizedBox(height: KSpace.md),
        KButton(
          key: const Key('friends-log-in'),
          label: 'Log in',
          variant: KButtonVariant.outline,
          expand: true,
          onPressed: () => go('/login'),
        ),
      ],
    );
  }
}

/// For a guest who taps Friends: create an account or log in.
Future<void> showFriendsSignIn(BuildContext context) => showKBottomSheet<void>(
  context: context,
  title: 'Friends',
  builder: (sheet) =>
      FriendsSignInPrompt(onGo: () => Navigator.of(sheet).pop()),
);
