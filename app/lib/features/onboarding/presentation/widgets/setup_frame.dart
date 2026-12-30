import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/player/presentation/widgets/mini_player.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// [child], a setup question, with the first message still playing in the
/// mini player underneath. Nothing is added once setup is done (Switch
/// branch opens the same screen from More) or while nothing is loaded.
class SetupFrame extends ConsumerWidget {
  const SetupFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown =
        ref.watch(currentSermonProvider) != null &&
        !ref.watch(onboardingRepositoryProvider).isCompleted &&
        // Out of the way of the keyboard, as over the tabs.
        MediaQuery.viewInsetsOf(context).bottom == 0;
    return ColoredBox(
      color: context.k.bg,
      child: Column(
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: shown,
              child: child,
            ),
          ),
          if (shown)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: KSpace.md),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: KSize.maxContentWidth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      KSize.navInsetX,
                      KSpace.md,
                      KSize.navInsetX,
                      0,
                    ),
                    // The plain player: no queue, suggestions or menu until
                    // setup is done.
                    child: MiniPlayer(
                      simple: true,
                      onOpen: () => context.push('/player?setup'),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
