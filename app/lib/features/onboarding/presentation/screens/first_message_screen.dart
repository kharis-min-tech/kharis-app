import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/messages/presentation/message_list.dart';
import 'package:kharis_app/features/onboarding/data/starter_messages.dart';
import 'package:kharis_app/features/player/data/first_hints.dart';
import 'package:kharis_app/features/player/presentation/playback_launcher.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/features/player/presentation/widgets/seek_bar.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// `/first-message`, the first step after Welcome: one question, answered
/// with a message. A tap plays it here, in the real controls, and setting up
/// carries on while it plays (see [SetupFrame]). Nothing plays until then.
///
/// Each need leads to one message under half an hour; the most recent
/// message is offered too, with its real length. With no library to choose
/// from (offline on the first launch) this step steps aside.
class FirstMessageScreen extends ConsumerStatefulWidget {
  const FirstMessageScreen({super.key});

  @override
  ConsumerState<FirstMessageScreen> createState() => _FirstMessageScreenState();
}

class _FirstMessageScreenState extends ConsumerState<FirstMessageScreen> {
  static const _next = '/role-selection';

  Sermon? _playing;

  void _play(Sermon sermon) {
    ref.read(firstHintsProvider).begin();
    setState(() => _playing = sermon);
    unawaited(startAudioPlayback(ref, sermon, queue: seriesQueue(ref, sermon)));
  }

  void _back() {
    if (_playing != null) {
      setState(() => _playing = null);
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sermonLibraryProvider, (_, library) {
      if (library.loaded && library.sermons.isEmpty) context.go(_next);
    });
    final playing = _playing;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: KSize.maxContentWidth,
              ),
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : KMotion.pop,
                child: playing == null
                    ? _Choose(
                        key: const ValueKey('choose'),
                        onPlay: _play,
                        onSkip: () => context.go(_next),
                      )
                    : _Listen(
                        key: const ValueKey('listen'),
                        sermon: playing,
                        onContinue: () => context.go(_next),
                        onOther: _back,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The question and its answers.
class _Choose extends ConsumerWidget {
  const _Choose({super.key, required this.onPlay, required this.onSkip});

  final ValueChanged<Sermon> onPlay;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final choices = ref.watch(firstChoicesProvider);
    final loading = choices.starters.isEmpty && choices.latest == null;
    final latest = [
      if (choices.latest case final s?) ('Most recent', s),
      if (choices.latestPhaseTwo case final s?)
        ('Most recent, Kharis Phase Two', s),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: KSpace.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: KSpace.gutter),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: KDoveMark(size: KSize.thumb),
            ),
          ),
          const SizedBox(height: KSpace.x3),
          const KScreenHeader(title: 'What do you need today?'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: KSpace.md),
                Text(
                  'Pick one and it starts playing. You can set up while '
                  'you listen.',
                  style: KharisText.body.copyWith(color: k.muted),
                ),
                const SizedBox(height: KSpace.section),
                if (loading)
                  Semantics(
                    label: 'Loading messages',
                    child: Column(
                      children: [
                        for (final _ in StarterNeed.values) ...[
                          const KSkeleton(
                            height: KSize.listRow,
                            radius: KRadius.card,
                          ),
                          const SizedBox(height: KSpace.md),
                        ],
                      ],
                    ),
                  )
                else ...[
                  if (choices.starters.isNotEmpty) ...[
                    const KSectionHeader(title: 'Under half an hour'),
                    KListGroup(
                      children: [
                        for (final (:need, :sermon) in choices.starters)
                          _Answer(
                            key: ValueKey('first-${need.name}'),
                            title: need.label,
                            sermon: sermon,
                            onPlay: onPlay,
                          ),
                      ],
                    ),
                  ],
                  if (latest.isNotEmpty) ...[
                    const SizedBox(height: KSpace.section),
                    const KSectionHeader(title: 'Or start with the latest'),
                    KListGroup(
                      children: [
                        for (final (i, (label, sermon)) in latest.indexed)
                          _Answer(
                            key: ValueKey('first-latest-$i'),
                            title: label,
                            sermon: sermon,
                            onPlay: onPlay,
                          ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: KSpace.x3),
                Center(
                  child: KTextLink(
                    key: const Key('first-skip'),
                    label: 'Skip for now',
                    onTap: onSkip,
                  ),
                ),
                Center(
                  child: KTextLink(
                    key: const Key('first-sign-in'),
                    label: 'I already have an account',
                    onTap: () => context.go('/login'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One answer: what they need, over the message and how long it is.
class _Answer extends StatelessWidget {
  const _Answer({
    super.key,
    required this.title,
    required this.sermon,
    required this.onPlay,
  });

  final String title;
  final Sermon sermon;
  final ValueChanged<Sermon> onPlay;

  @override
  Widget build(BuildContext context) => KListRow(
    title: title,
    meta: [sermon.title, ?messageLength(sermon.duration)].join(' · '),
    leading: const KIconTile(KIcons.play),
    onTap: () => onPlay(sermon),
  );
}

/// The message, playing, in the player's own controls.
class _Listen extends ConsumerWidget {
  const _Listen({
    super.key,
    required this.sermon,
    required this.onContinue,
    required this.onOther,
  });

  final Sermon sermon;
  final VoidCallback onContinue;
  final VoidCallback onOther;

  static const double _artwork = 220;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    // Autoplay, or the lock screen, may have moved on.
    final current = ref.watch(currentSermonProvider) ?? sermon;
    final image = messageArtwork(current, size: 3 * _artwork.round());
    return SingleChildScrollView(
      padding: const EdgeInsets.all(KSpace.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: KSpace.x3),
          Center(
            child: ClipRRect(
              borderRadius: const BorderRadius.all(
                Radius.circular(KRadius.card),
              ),
              child: SizedBox.square(
                dimension: _artwork,
                child: ColoredBox(
                  color: k.surface2,
                  child: image == null
                      ? Center(child: KIcon(KIcons.soundwave, color: k.muted))
                      : Image(
                          image: image,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                          errorBuilder: (_, _, _) => Center(
                            child: KIcon(KIcons.soundwave, color: k.muted),
                          ),
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: KSpace.gutter),
          Text(
            current.title,
            textAlign: TextAlign.center,
            style: KharisText.pageTitle.copyWith(color: k.text),
          ),
          if (current.speaker.trim().isNotEmpty) ...[
            const SizedBox(height: KSpace.xs),
            Text(
              current.speaker.trim(),
              textAlign: TextAlign.center,
              style: KharisText.meta.copyWith(color: k.muted),
            ),
          ],
          const SizedBox(height: KSpace.gutter),
          SeekBar(
            position: ref.watch(positionProvider).valueOrNull ?? Duration.zero,
            duration: ref.watch(durationProvider).valueOrNull ?? Duration.zero,
            onSeek: ref.read(audioPlayerServiceProvider).seek,
            seed: current.id.hashCode,
          ),
          const SizedBox(height: KSpace.x3),
          PlayerControls(
            simple: true,
            onRestart: () => unawaited(
              startAudioPlayback(
                ref,
                current,
                queue: seriesQueue(ref, current),
              ),
            ),
          ),
          const SizedBox(height: KSpace.section),
          KButton(
            key: const Key('first-continue'),
            label: 'Keep listening while we set up',
            size: KButtonSize.cta,
            expand: true,
            maxLines: 2,
            onPressed: onContinue,
          ),
          const SizedBox(height: KSpace.md),
          Center(
            child: KTextLink(
              key: const Key('first-other'),
              label: 'Choose something else',
              onTap: onOther,
            ),
          ),
        ],
      ),
    );
  }
}
