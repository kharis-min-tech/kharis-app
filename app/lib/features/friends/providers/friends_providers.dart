import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/core/constants/app_links.dart';
import 'package:kharis_app/features/bible/presentation/bible_routes.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/verse_marks_provider.dart';

import '../data/friend_models.dart';
import '../data/friends_repository.dart';
import '../data/sample_friends.dart';

/// Whether Friends opens. Off in release builds until the friends backend
/// exists: More keeps its "Coming soon" tile there.
final friendsEnabledProvider = Provider<bool>((ref) => kDebugMode);

/// Whether a fresh stand-in starts with sample friends (debug builds).
final friendsSampleDataProvider = Provider<bool>((ref) => kDebugMode);

/// The member's friends. On this device only for now; see
/// [LocalFriendsRepository].
final friendsRepositoryProvider = Provider<FriendsRepository>((ref) {
  final sample = ref.watch(friendsSampleDataProvider);
  final clock = ref.watch(clockProvider);
  final repository = LocalFriendsRepository(
    ref.watch(cacheServiceProvider),
    directory: sample ? kSampleDirectory : const {},
    clock: clock,
  );
  if (sample && repository.isEmpty) seedSampleFriends(repository, clock());
  return repository;
});

/// The friends repository, for providers that read it: watching this
/// rebuilds them on every change. (The repository object stays the same, so
/// the change count is what tells dependents something moved.)
final _friendsTickProvider = Provider<int>((ref) {
  final changes = ref.watch(friendsRepositoryProvider).changes;
  void changed() => ref.invalidateSelf();
  changes.addListener(changed);
  ref.onDispose(() => changes.removeListener(changed));
  return changes.value;
});

FriendsRepository _watchFriends(Ref ref) {
  ref.watch(_friendsTickProvider);
  return ref.watch(friendsRepositoryProvider);
}

/// Friends, by first name.
final friendsProvider = Provider<List<Friend>>((ref) {
  return [
    for (final p in _watchFriends(ref).people)
      if (p.isFriend) p,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});

/// Requests waiting for the member's answer, newest first.
final incomingRequestsProvider = Provider<List<Friend>>((ref) {
  return [
    for (final p in _watchFriends(ref).people)
      if (p.status == FriendStatus.incoming) p,
  ]..sort((a, b) => b.since.compareTo(a.since));
});

/// Requests the member sent that are still waiting, newest first.
final outgoingRequestsProvider = Provider<List<Friend>>((ref) {
  return [
    for (final p in _watchFriends(ref).people)
      if (p.status == FriendStatus.outgoing) p,
  ]..sort((a, b) => b.since.compareTo(a.since));
});

/// One person by id: a friend or a request. Null once they are gone.
final friendByIdProvider = Provider.family<Friend?, String>((ref, id) {
  for (final p in _watchFriends(ref).people) {
    if (p.id == id) return p;
  }
  return null;
});

/// What the member and [friendId] have shared, oldest first.
final sharesWithProvider = Provider.family<List<FriendShare>, String>((
  ref,
  friendId,
) {
  return [
    for (final s in _watchFriends(ref).shares)
      if (s.friendId == friendId) s,
  ]..sort((a, b) => a.sentAt.compareTo(b.sentAt));
});

/// How many things [friendId] shared that the member has not seen.
final unseenFromProvider = Provider.family<int, String>((ref, friendId) {
  return ref
      .watch(sharesWithProvider(friendId))
      .where((s) => !s.fromMe && !s.seen)
      .length;
});

/// What friends have been reading, newest first; only current friends.
final friendActivityProvider = Provider<List<FriendActivity>>((ref) {
  final friends = {for (final f in ref.watch(friendsProvider)) f.id};
  return [
    for (final a in _watchFriends(ref).activity)
      if (friends.contains(a.friendId)) a,
  ];
});

/// Friends on the plan [planId].
final friendsOnPlanProvider = Provider.family<List<Friend>, String>((
  ref,
  planId,
) {
  return [
    for (final f in ref.watch(friendsProvider))
      if (f.planIds.contains(planId)) f,
  ];
});

/// What More's Friends tile says: requests first, then new shares, then
/// how many friends.
final friendsSummaryProvider = Provider<String>((ref) {
  final requests = ref.watch(incomingRequestsProvider).length;
  if (requests > 0) {
    return requests == 1 ? '1 request' : '$requests requests';
  }
  final friends = ref.watch(friendsProvider);
  final unseen = friends.fold<int>(
    0,
    (n, f) => n + ref.watch(unseenFromProvider(f.id)),
  );
  if (unseen > 0) return '$unseen new';
  if (friends.isEmpty) return 'Add friends';
  return friends.length == 1 ? '1 friend' : '${friends.length} friends';
});

/// Friends' notes on the message [messageId] (its canonical id), with the
/// friend who wrote each. Sample notes until the friends backend exists;
/// none when Friends is off or has no sample data.
final friendMessageNotesProvider =
    Provider.family<List<(Friend, FriendMessageNote)>, String>((
      ref,
      messageId,
    ) {
      if (!ref.watch(friendsEnabledProvider) ||
          !ref.watch(friendsSampleDataProvider)) {
        return const [];
      }
      final friends = {for (final f in ref.watch(friendsProvider)) f.id: f};
      return [
        for (final note in kSampleMessageNotes)
          if (friends[note.friendId] case final friend?) (friend, note),
      ];
    });

/// Friends' notes on the verses of one chapter, by verse number, with the
/// friend who wrote each. Sample notes until the friends backend exists;
/// none when Friends is off or has no sample data.
final friendVerseNotesProvider =
    Provider.family<
      Map<int, List<(Friend, String)>>,
      ({String book, int chapter})
    >((ref, chapter) {
      if (!ref.watch(friendsEnabledProvider) ||
          !ref.watch(friendsSampleDataProvider)) {
        return const {};
      }
      final friends = {for (final f in ref.watch(friendsProvider)) f.id: f};
      return {
        for (final MapEntry(key: verse, value: notes)
            in kSampleVerseNotes.entries)
          verse: [
            for (final (id, text) in notes)
              if (friends[id] case final friend?) (friend, text),
          ],
      }..removeWhere((_, notes) => notes.isEmpty);
    });

/// A note a friend wrote on a verse or a message, for Friends.
@immutable
class FriendNoteItem {
  const FriendNoteItem({
    required this.friend,
    required this.title,
    required this.text,
    required this.path,
    required this.isVerse,
  });

  final Friend friend;

  /// "John 3:16", or the message's title and the moment: "Faith · 3:10".
  final String title;
  final String text;

  /// Where it opens: the verse in the reader, or the message at the moment.
  final String path;
  final bool isVerse;
}

/// Every note friends wrote on verses and messages, or only [friendId]'s.
/// Sample notes until the friends backend exists: the verse notes sit in
/// [kSampleVerseNoteChapters], the message notes on the newest message.
final friendNotesProvider = Provider.family<List<FriendNoteItem>, String?>((
  ref,
  friendId,
) {
  if (!ref.watch(friendsEnabledProvider) ||
      !ref.watch(friendsSampleDataProvider)) {
    return const [];
  }
  final friends = {for (final f in ref.watch(friendsProvider)) f.id: f};
  bool wanted(String id) =>
      friends.containsKey(id) && (friendId == null || id == friendId);
  final items = <FriendNoteItem>[];

  for (final MapEntry(key: verse, value: notes) in kSampleVerseNotes.entries) {
    final at = kSampleVerseNoteChapters[verse];
    if (at == null) continue;
    final ref0 = VerseRef(at.$1, at.$2, verse);
    for (final (id, text) in notes) {
      if (!wanted(id)) continue;
      items.add(
        FriendNoteItem(
          friend: friends[id]!,
          title: ref0.reference,
          text: text,
          path: bibleReaderPath(ref0.location, openVerse: true),
          isVerse: true,
        ),
      );
    }
  }

  final message = ref.watch(sermonsProvider).valueOrNull?.firstOrNull;
  if (message != null) {
    final canonical = NoteTimelineKey.of(message).canonical;
    for (final note in kSampleMessageNotes) {
      if (!wanted(note.friendId)) continue;
      final link = AppLinks.message(canonical, at: note.at);
      final s = note.at.inSeconds.remainder(60).toString().padLeft(2, '0');
      items.add(
        FriendNoteItem(
          friend: friends[note.friendId]!,
          title: '${message.title} \u00b7 ${note.at.inMinutes}:$s',
          text: note.text,
          path: Uri(
            path: link.path,
            query: link.query.isEmpty ? null : link.query,
          ).toString(),
          isVerse: false,
        ),
      );
    }
  }
  return items;
});

/// Every plan and challenge a friend is on, with the friends on each.
final friendsPlansProvider = Provider<List<(ReadingPlan, List<Friend>)>>((ref) {
  final byPlan = <String, List<Friend>>{};
  for (final f in ref.watch(friendsProvider)) {
    for (final id in f.planIds) {
      (byPlan[id] ??= []).add(f);
    }
  }
  return [
    for (final MapEntry(:key, :value) in byPlan.entries)
      if (readingPlanById(key) case final plan?) (plan, value),
  ];
});
