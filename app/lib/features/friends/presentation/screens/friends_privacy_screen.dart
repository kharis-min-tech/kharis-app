import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'package:kharis_app/shared/providers/cache_provider.dart';

import '../../data/friend_models.dart';
import '../../providers/friends_providers.dart';
import '../../providers/friends_sync.dart';
import '../widgets/suggested_for_you.dart';

/// Who can find the member in search, suggestions and contacts, and whether
/// friends see their progress (`/friends/privacy`). With [setup] it is the
/// last step of setting up the app, once after creating an account:
/// findability, then the first People You May Know, then Home.
class FriendsPrivacyScreen extends ConsumerWidget {
  const FriendsPrivacyScreen({super.key, this.setup = false});

  final bool setup;

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    FriendsSettings next,
  ) async {
    try {
      await ref.read(friendsSettingsProvider.notifier).save(next);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiError.describe(error)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final async = ref.watch(friendsSettingsProvider);
    final settings = async.valueOrNull;

    final body = settings == null
        ? (async.hasError
              ? Text(
                  ApiError.describe(async.error!),
                  key: const Key('friends-privacy-error'),
                  style: KharisText.body.copyWith(color: k.muted),
                )
              : const KSkeleton(height: 200))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const KSectionHeader(title: 'Who can find you'),
              for (final option in Findability.values) ...[
                KOptionCard(
                  key: Key('friends-findability-${option.api}'),
                  title: option.label,
                  meta: option.hint,
                  selected: settings.findability == option,
                  onTap: () => _save(
                    context,
                    ref,
                    settings.copyWith(findability: option),
                  ),
                ),
                const SizedBox(height: KSpace.md),
              ],
              Text(
                'This is for search, People You May Know and contacts. Anyone '
                'you give your friend code to can still add you.',
                style: KharisText.caption.copyWith(color: k.muted),
              ),
              if (!setup) ...[
                const SizedBox(height: KSpace.section),
                const KSectionHeader(title: 'Your progress'),
                KListGroup(
                  children: [
                    KListRow(
                      key: const Key('friends-share-progress'),
                      title: 'Share my progress with friends',
                      meta:
                          'Friends see your plans and whether you have read '
                          "today's passage and listened to the latest message",
                      trailing: KSwitch(
                        value: settings.shareProgress,
                        semanticLabel: 'Share my progress with friends',
                        onChanged: (value) => _save(
                          context,
                          ref,
                          settings.copyWith(shareProgress: value),
                        ),
                      ),
                    ),
                    KListRow(
                      key: const Key('friends-allow-nudges'),
                      title: 'Let friends nudge me',
                      meta: settings.shareProgress
                          ? 'At most one nudge a day, between 8am and 9pm'
                          : 'Needs your progress shared',
                      trailing: KSwitch(
                        value: settings.allowNudges && settings.shareProgress,
                        semanticLabel: 'Let friends nudge me',
                        onChanged: settings.shareProgress
                            ? (value) => _save(
                                context,
                                ref,
                                settings.copyWith(allowNudges: value),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KSize.maxContentWidth),
            child: ListView(
              padding: const EdgeInsets.only(
                top: KSpace.md,
                bottom: KSize.contentBottomPad,
              ),
              children: [
                KScreenHeader(
                  title: setup ? 'Finding friends' : 'Friends privacy',
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (setup) ...[
                        Text(
                          'Friends on Kharis read the Bible together and send '
                          'each other verses and messages. Choose who can '
                          'find you. You can change this any time in Friends.',
                          style: KharisText.body.copyWith(color: k.muted),
                        ),
                        const SizedBox(height: KSpace.x3),
                      ],
                      body,
                    ],
                  ),
                ),
                // A new member's first People You May Know, before Home.
                if (setup)
                  const SuggestedForYou(
                    padding: EdgeInsets.only(top: KSpace.section),
                    showSeeAll: false,
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (setup) ...[
                        const SizedBox(height: KSpace.section),
                        KButton(
                          key: const Key('friends-privacy-continue'),
                          label: 'Continue',
                          size: KButtonSize.cta,
                          expand: true,
                          onPressed: () {
                            final member = ref.read(friendsMemberIdProvider);
                            if (member != null) {
                              ref
                                  .read(cacheServiceProvider)
                                  .cachePreference(
                                    friendsPrivacyAskedKey(member),
                                    true,
                                  );
                            }
                            context.go('/home');
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
