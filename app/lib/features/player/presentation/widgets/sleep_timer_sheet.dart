import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/player/data/sleep_timer.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The sleep timer's choices: the end of the message playing (with how long
/// that is), 15, 30 or 45 minutes, an hour, or Off, as radio rows. The one
/// set is ticked, a countdown with its time left. Choosing sets the timer
/// and closes the sheet.
class SleepTimerSheet extends ConsumerWidget {
  const SleepTimerSheet({super.key, this.onChosen});

  /// Called once a choice is made; the sheet closes itself when shown with
  /// [show].
  final VoidCallback? onChosen;

  /// Shows the sleep timer in a bottom sheet.
  static Future<void> show(BuildContext context) => showKBottomSheet<void>(
    context: context,
    title: 'Sleep timer',
    builder: (sheetContext) =>
        SleepTimerSheet(onChosen: () => Navigator.of(sheetContext).maybePop()),
  );

  static const int _off = 0;
  static const int _endOfMessage = -1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final timer = ref.watch(sleepTimerProvider);
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final duration =
        ref.watch(durationProvider).valueOrNull ??
        ref.watch(currentSermonProvider)?.duration;
    final messageLeft = duration == null || duration <= position
        ? null
        : duration - position;

    return ValueListenableBuilder<SleepTimerState>(
      valueListenable: timer.state,
      builder: (context, state, _) {
        final selected = state.endOfMessage
            ? _endOfMessage
            : state.length?.inMinutes ?? _off;
        String preset(Duration length) {
          final name = length.inMinutes == 60
              ? '1 hour'
              : '${length.inMinutes} minutes';
          final left = state.remaining;
          return state.length == length && left != null
              ? '$name (stops in ${sleepTimeLabel(left)})'
              : name;
        }

        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KSortSheet<int>(
                options: [
                  KSortOption(
                    value: _endOfMessage,
                    label: messageLeft == null
                        ? 'End of this message'
                        : 'End of this message '
                              '(in ${sleepTimeLabel(messageLeft)})',
                  ),
                  for (final length in SleepTimer.presets)
                    KSortOption(value: length.inMinutes, label: preset(length)),
                  const KSortOption(value: _off, label: 'Off'),
                ],
                selected: selected,
                onSelected: (minutes) {
                  unawaited(switch (minutes) {
                    _off => timer.cancel(),
                    _endOfMessage => timer.endOfMessage(),
                    _ => timer.start(Duration(minutes: minutes)),
                  });
                  onChosen?.call();
                },
              ),
              const SizedBox(height: KSpace.xl),
              Text(
                'It fades out gently, then pauses and keeps your place, so '
                'tomorrow you pick up where you drifted off. Autoplay won’t '
                'start the next message.',
                style: KharisText.meta.copyWith(color: k.muted),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// "44 min", "1 h 5 min", "under a minute".
String sleepTimeLabel(Duration left) {
  if (left.inSeconds < 60) return 'under a minute';
  final minutes = (left.inSeconds / 60).ceil();
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// The player's moon: opens [SleepTimerSheet]. While the timer is set it is
/// highlighted, with a countdown's minutes left under it.
class SleepTimerButton extends ConsumerWidget {
  const SleepTimerButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final timer = ref.watch(sleepTimerProvider);
    return ValueListenableBuilder<SleepTimerState>(
      valueListenable: timer.state,
      builder: (context, state, _) {
        final left = state.remaining;
        final label = switch (state) {
          SleepTimerState(endOfMessage: true) =>
            'Sleep timer, stopping at the end of this message',
          _ when left != null =>
            'Sleep timer, stopping in ${sleepTimeLabel(left)}',
          _ => 'Sleep timer',
        };
        final button = KIconButton(
          key: const Key('player-sleep'),
          icon: KIcons.moon,
          glyph: KPop(
            value: state.isOn,
            when: (_, on) => on,
            child: KIcon(
              state.isOn ? KIcons.moonFilled : KIcons.moon,
              color: state.isOn ? k.primaryText : null,
            ),
          ),
          label: label,
          variant: state.isOn
              ? KIconButtonVariant.filled
              : KIconButtonVariant.plain,
          color: state.isOn ? k.primaryText : null,
          onPressed: () => unawaited(SleepTimerSheet.show(context)),
        );
        if (left == null) return button;
        // Under the moon, so the transport row keeps its width.
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            button,
            ExcludeSemantics(
              child: Text(
                '${(left.inSeconds / 60).ceil()} min',
                key: const Key('player-sleep-left'),
                style: KharisText.small.copyWith(color: k.primaryText),
              ),
            ),
          ],
        );
      },
    );
  }
}
