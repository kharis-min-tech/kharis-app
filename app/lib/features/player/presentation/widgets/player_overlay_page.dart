import 'package:flutter/material.dart';

import 'package:kharis_app/features/player/presentation/widgets/mini_player.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/ui/components/components.dart';

/// A page that rises over the player, such as Notes or Transcript: ⌄ back to
/// the player, the page's name over the message's, and the mini player
/// docked at the bottom so playback stays in reach (tapping it, like ⌄,
/// goes back to the player).
///
/// While watching, the audio engine holds nothing, so no mini player shows.
class PlayerOverlayPage extends StatelessWidget {
  const PlayerOverlayPage({
    super.key,
    required this.title,
    required this.sermon,
    required this.child,
    this.action,
  });

  /// "Notes" or "Transcript".
  final String title;

  /// The message the page belongs to; its title sits under [title].
  final Sermon sermon;

  final Widget child;

  /// An action on the right of the header, such as Share.
  final Widget? action;

  /// Pushes the page over the player. [dismissible] lets a drag down close
  /// it; editors pass false, so a stray swipe never throws away typing.
  static Future<void> open(
    BuildContext context, {
    required String title,
    required Sermon sermon,
    required Widget child,
    Widget? action,
    bool dismissible = true,
  }) => Navigator.of(context).push<void>(
    KRisingRoute<void>(
      dismissible: dismissible,
      builder: (_) => PlayerOverlayPage(
        title: title,
        sermon: sermon,
        action: action,
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    void back() => Navigator.of(context).maybePop();
    return Scaffold(
      backgroundColor: k.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
              child: Row(
                children: [
                  KIconButton(
                    key: const Key('player-page-back'),
                    icon: KIcons.chevronDown,
                    label: 'Back to the player',
                    onPressed: back,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: KharisText.section.copyWith(color: k.text),
                          ),
                        ),
                        Text(
                          sermon.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KharisText.caption.copyWith(color: k.muted),
                        ),
                      ],
                    ),
                  ),
                  action ?? const SizedBox(width: KSize.touchMin),
                ],
              ),
            ),
            const SizedBox(height: KSpace.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
                child: child,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.xl,
                KSpace.md,
                KSpace.xl,
                KSpace.md,
              ),
              child: MiniPlayer(onOpen: back),
            ),
          ],
        ),
      ),
    );
  }
}
