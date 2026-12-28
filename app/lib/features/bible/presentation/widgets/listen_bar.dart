import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:kharis_app/features/bible/presentation/bible_listening_provider.dart';
import 'package:kharis_app/features/home/data/kharis_bible_api.dart';
import 'package:kharis_app/ui/components/components.dart';

/// Bible Brain's terms, which its licence asks apps to pass on.
final Uri kBibleBrainTerms = Uri.parse(
  'https://www.faithcomesbyhearing.com/bible-brain/terms-conditions',
);

String _clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

String speedLabel(double speed) =>
    '${speed.toString().replaceFirst(RegExp(r'\.0$'), '')}\u00d7';

/// The controls for the chapter being read aloud, held above the text: play
/// or pause, the verse and time, the speed (which opens the options) and
/// close.
class ListenBar extends ConsumerWidget {
  const ListenBar({super.key, required this.title});

  /// The chapter, for example "John 3".
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listening = ref.watch(bibleListeningProvider);
    if (listening == null) return const SizedBox.shrink();
    final k = context.k;
    final controller = ref.read(bibleListeningProvider.notifier);
    final speed = ref.watch(listeningPreferencesProvider).speed;
    final duration = listening.duration;
    final verse = listening.verse;
    final failed = listening.status == ListeningStatus.failed;
    final detail = failed
        ? 'Didn\u2019t play. Tap play to try again.'
        : [
            if (verse != null) 'Verse $verse',
            if (duration != null)
              '${_clock(listening.position)} of ${_clock(duration)}',
          ].join(' \u00b7 ');

    return KCard(
      key: const Key('bible-listen-bar'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              KPlayButton(
                key: const Key('bible-listen-toggle'),
                size: KSize.touchMin,
                playing: listening.status == ListeningStatus.playing,
                loading: listening.status == ListeningStatus.loading,
                onPressed: () => unawaited(controller.toggle()),
              ),
              const SizedBox(width: KSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$title \u00b7 ${listening.version.abbreviation}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.itemTitle.copyWith(color: k.text),
                    ),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.caption.copyWith(color: k.muted),
                    ),
                  ],
                ),
              ),
              KTransportTextButton(
                key: const Key('bible-listen-options'),
                text: speedLabel(speed),
                label: 'Speed ${speedLabel(speed)}. Listening options',
                onPressed: () => unawaited(
                  showKBottomSheet<void>(
                    context: context,
                    title: 'Listening options',
                    builder: (_) => const ListeningOptions(),
                  ),
                ),
              ),
              KIconButton(
                key: const Key('bible-listen-close'),
                icon: KIcons.close,
                label: 'Stop listening',
                onPressed: () => unawaited(controller.stop()),
              ),
            ],
          ),
          const SizedBox(height: KSpace.md),
          KProgressBar(
            value: duration == null || duration == Duration.zero
                ? 0
                : listening.position.inMilliseconds / duration.inMilliseconds,
          ),
        ],
      ),
    );
  }
}

/// The voice and the speed, then the recording's copyright.
class ListeningOptions extends ConsumerWidget {
  const ListeningOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final audio = ref.watch(bibleListeningProvider.select((l) => l?.audio));
    final preferences = ref.watch(listeningPreferencesProvider);
    final controller = ref.read(listeningPreferencesProvider.notifier);
    final styles = audio?.styles ?? const <BibleAudioStyle>[];

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: Semantics(
        header: true,
        child: Text(text, style: KharisText.itemTitle.copyWith(color: k.text)),
      ),
    );

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (styles.length > 1) ...[
            label('Voice'),
            KSegmentedControl(
              segments: [
                for (final (style, name) in const [
                  (BibleAudioStyle.drama, 'Dramatised'),
                  (BibleAudioStyle.plain, 'One reader'),
                ])
                  KSegment(
                    key: Key('bible-voice-${style.name}'),
                    label: name,
                    semanticLabel: name,
                    selected: audio?.style == style,
                    onTap: () => unawaited(controller.setStyle(style)),
                  ),
              ],
            ),
            const SizedBox(height: KSpace.gutter),
          ],
          label('Speed'),
          KSegmentedControl(
            segments: [
              for (final speed in ListeningPreferencesController.speeds)
                KSegment(
                  key: Key('bible-speed-$speed'),
                  label: speedLabel(speed),
                  semanticLabel: 'Speed ${speedLabel(speed)}',
                  selected: preferences.speed == speed,
                  onTap: () => unawaited(controller.setSpeed(speed)),
                ),
            ],
          ),
          const SizedBox(height: KSpace.gutter),
          BibleMediaCredit(copyright: audio?.copyright),
        ],
      ),
    );
  }
}

/// The copyright of a recording or film, and Bible Brain's terms.
class BibleMediaCredit extends StatelessWidget {
  const BibleMediaCredit({super.key, required this.copyright, this.color});

  final String? copyright;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = KharisText.caption.copyWith(color: color ?? context.k.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (copyright case final text? when text.isNotEmpty) ...[
          Text(text, style: style),
          const SizedBox(height: KSpace.md),
        ],
        InkWell(
          key: const Key('bible-brain-terms'),
          onTap: () => unawaited(
            launchUrl(kBibleBrainTerms, mode: LaunchMode.externalApplication),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: KSize.touchMin),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'Provided by Faith Comes By Hearing. Terms of use',
                style: style.copyWith(decoration: TextDecoration.underline),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
