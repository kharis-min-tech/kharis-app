import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/material.dart';
import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';

/// The few things a new listener is told, each at the moment it is useful
/// instead of in a tour.
enum FirstHint {
  /// Their first pause well into a message.
  placeSaved('Your place is saved. Come back any time and carry on.'),

  /// The player open on a message with a transcript.
  transcript('Tap Transcript to read along.'),

  /// Their first message, finished.
  keepIt('Enjoyed it? Tap the heart in the player to keep it.');

  const FirstHint(this.text);

  final String text;
}

/// Decides when a [FirstHint] may show: only for people who began with a
/// message in onboarding, each hint once, at most one a day, and never for
/// something they have already found.
class FirstHints {
  FirstHints(this._prefs, this._clock);

  final SharedPreferences? _prefs;
  final DateTime Function() _clock;

  static const _onKey = 'first_hints_on';
  static const _doneKey = 'first_hints_done';
  static const _dayKey = 'first_hints_day';

  /// Listening long enough that losing the place would hurt.
  static const Duration pauseAfter = Duration(minutes: 5);

  /// Turns hints on, for someone starting out.
  void begin() => _prefs?.setBool(_onKey, true);

  List<String> get _done => _prefs?.getStringList(_doneKey) ?? const [];

  /// They have used what [hint] points at: never show it.
  void found(FirstHint hint) {
    if (_done.contains(hint.name)) return;
    _prefs?.setStringList(_doneKey, [..._done, hint.name]);
  }

  /// Whether to show [hint] now; saying yes counts as shown.
  bool take(FirstHint hint) {
    final prefs = _prefs;
    if (prefs == null || prefs.getBool(_onKey) != true) return false;
    if (_done.contains(hint.name)) return false;
    final now = _clock();
    final today = '${now.year}-${now.month}-${now.day}';
    if (prefs.getString(_dayKey) == today) return false;
    prefs.setString(_dayKey, today);
    found(hint);
    return true;
  }

  /// Shows [hint] if it is time for it.
  void offer(FirstHint hint) {
    final messenger = kharisMessengerKey.currentState;
    if (messenger == null || !take(hint)) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(hint.text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
      ),
    );
  }
}

final firstHintsProvider = Provider<FirstHints>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPreferencesProvider);
  } catch (_) {
    // No preferences (a test without them): no hints.
  }
  return FirstHints(prefs, ref.watch(clockProvider));
});

/// Watches playback for the moments the hints belong to.
final firstHintMomentsProvider = Provider<void>((ref) {
  ref.listen(playerStateProvider, (before, after) {
    final was = before?.valueOrNull;
    final now = after.valueOrNull;
    if (was == null || now == null) return;
    final hints = ref.read(firstHintsProvider);
    if (now.processingState == ProcessingState.completed) {
      if (was.processingState != ProcessingState.completed) {
        hints.offer(FirstHint.keepIt);
      }
    } else if (was.playing &&
        !now.playing &&
        now.processingState == ProcessingState.ready &&
        ref.read(audioPlayerServiceProvider).position >=
            FirstHints.pauseAfter) {
      hints.offer(FirstHint.placeSaved);
    }
  });
});
