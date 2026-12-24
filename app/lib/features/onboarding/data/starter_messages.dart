import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';

/// The longest a first message picked by need may be. People are trying the
/// app out: under half an hour is an easy yes.
const Duration kStarterMaxLength = Duration(minutes: 30);

/// Shorter than this is a clip or a prayer, not a first message.
const Duration kStarterMinLength = Duration(minutes: 8);

/// How fresh a Kharis Phase Two message must be to be offered as the most
/// recent one. Older than this it isn't news, so it isn't offered.
const Duration kPhaseTwoFresh = Duration(days: 60);

/// What someone might open the app for, and the message that answers it.
///
/// [ids] are the picks, best first. They are PROVISIONAL (24 Dec 2026):
/// chosen from titles, lengths and transcripts, and still to be listened to
/// and agreed by a pastor. When none is in the library, the newest short
/// message from [themes] stands in.
enum StarterNeed {
  peace(
    'Peace in a hard season',
    ids: ['89394', '65326'],
    themes: {'Healing & Wholeness', 'Faith & Growth'},
  ),
  newToFaith(
    'I’m new to faith',
    ids: ['73165', '51876'],
    themes: {'Grace & Salvation', 'Knowing God'},
  ),
  prayer(
    'Help with prayer',
    ids: ['67177', '73490'],
    themes: {'Prayer & Fasting'},
  ),
  closer(
    'To be closer to God',
    ids: ['89137', '83934'],
    themes: {'Worship & Presence', 'Knowing God'},
  );

  const StarterNeed(this.label, {required this.ids, required this.themes});

  final String label;
  final List<String> ids;
  final Set<String> themes;
}

/// One of the choices on the first screen.
typedef StarterMessage = ({StarterNeed need, Sermon sermon});

bool _isStarterLength(Sermon s) {
  final d = s.duration;
  return d != null && d >= kStarterMinLength && d < kStarterMaxLength;
}

/// A later part of something: no place to begin.
final _laterPart = RegExp(
  r'\b(?:part|pt|day|week)\.?\s*(?:[2-9]|1\d|two|three|four|five)\b|\bII+\b',
  caseSensitive: false,
);

/// A short message for each need, none twice. A need with nothing suitable
/// is left out.
List<StarterMessage> starterMessages(List<Sermon> library) {
  final byId = {for (final s in library) s.id: s};
  final used = <String>{};
  bool suits(Sermon s) =>
      s.hasAudio && _isStarterLength(s) && !used.contains(s.id);
  final out = <StarterMessage>[];
  for (final need in StarterNeed.values) {
    Sermon? pick;
    for (final id in need.ids) {
      final s = byId[id];
      if (s != null && suits(s)) {
        pick = s;
        break;
      }
    }
    pick ??= _newest(
      library.where(
        (s) =>
            suits(s) &&
            need.themes.contains(sermonTopic(s)) &&
            !_laterPart.hasMatch(s.title),
      ),
    );
    if (pick == null) continue;
    used.add(pick.id);
    out.add((need: need, sermon: pick));
  }
  return out;
}

final _phaseTwoTag = RegExp(r'kp\s*2|phase\s*(?:2|two)', caseSensitive: false);

/// Whether the message was preached at Kharis Phase Two. The sermon site
/// says so with a tag, written several ways ("Kharis Phase 2", "KP2",
/// "KharisPhase2").
bool isPhaseTwo(Sermon s) => s.tags.any(_phaseTwoTag.hasMatch);

Sermon? _newest(Iterable<Sermon> sermons) {
  Sermon? best;
  for (final s in sermons) {
    final at = s.publishedAt;
    if (at == null) continue;
    if (best == null || at.isAfter(best.publishedAt!)) best = s;
  }
  return best;
}

/// The newest message to listen to: Kharis's own, or with [phaseTwo] Kharis
/// Phase Two's, which must be tagged and no older than [kPhaseTwoFresh].
Sermon? mostRecentMessage(
  List<Sermon> library, {
  required DateTime now,
  bool phaseTwo = false,
}) => _newest(
  library.where(
    (s) =>
        s.hasAudio &&
        isPhaseTwo(s) == phaseTwo &&
        (!phaseTwo ||
            (s.publishedAt?.isAfter(now.subtract(kPhaseTwoFresh)) ?? false)),
  ),
);

/// What the first screen offers.
typedef FirstChoices = ({
  List<StarterMessage> starters,
  Sermon? latest,
  Sermon? latestPhaseTwo,
});

final firstChoicesProvider = Provider<FirstChoices>((ref) {
  final library = ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
  final now = ref.watch(clockProvider)();
  return (
    starters: starterMessages(library),
    latest: mostRecentMessage(library, now: now),
    latestPhaseTwo: mostRecentMessage(library, now: now, phaseTwo: true),
  );
});

/// Whether the member already has a message, most often one a friend shared
/// with them: that was their first, so they aren't asked to choose another.
bool hasFirstMessage(Ref ref) {
  if (ref.read(audioPlayerServiceProvider).currentSermon != null) return true;
  try {
    return ref.read(cacheServiceProvider).getRecentlyPlayed().isNotEmpty;
  } catch (_) {
    return false;
  }
}
