import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/core/constants/app_links.dart';
import 'package:kharis_app/features/bible/presentation/bible_routes.dart';
import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/features/notes/data/notepad.dart';
import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/shared/network/network_request.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/verse_marks_provider.dart';

import '../data/api_friends_repository.dart';
import '../data/friend_discovery.dart';
import '../data/friend_models.dart';
import '../data/friends_api.dart';
import '../data/friends_repository.dart';
import 'friends_notes.dart';
import '../data/sample_friends.dart';

/// How Friends works on this phone right now.
enum FriendsMode {
  /// The friends backend is live and the member is signed in: everything
  /// comes from the Kharis API.
  live,

  /// A debug build while the friends backend is not live: sample people,
  /// labelled as sample data.
  sample,

  /// No one is signed in (a guest): Friends asks them to create an account
  /// or log in. No suggestions, and no one else's notes.
  signedOut,

  /// Friends is not offered: a release build without [kFriendsEnabled], or
  /// one whose backend is not live. No tile, no entry points, and Friends
  /// links go to Home.
  off,
}

/// Whether release builds offer Friends: off until it is passed with
/// `--dart-define=FRIENDS_ENABLED=true`, however the backend answers. Friends
/// has no report or block yet, which App Review requires of social features
/// (Guideline 1.2). Debug builds keep Friends for development.
const bool kFriendsEnabled = bool.fromEnvironment('FRIENDS_ENABLED');

/// Lets a test take the release path of [friendsModeProvider].
@visibleForTesting
bool debugFriendsAsRelease = false;

/// Set by tests (see test/flutter_test_config.dart) so no test reaches the
/// network to find out whether the friends backend is live.
@visibleForTesting
FriendsMode? debugFriendsModeOverride;

/// The signed-in member's id; null for guests and while signed out.
final friendsMemberIdProvider = Provider<String?>((ref) {
  return ref.watch(
    currentUserProvider.select((a) {
      final user = a.valueOrNull;
      return user == null || user.role == 'guest' || user.email.isEmpty
          ? null
          : user.id;
    }),
  );
});

final friendsApiProvider = Provider<FriendsApi>((ref) => FriendsApi());

/// Whether the friends backend is deployed, asked without the session token
/// (`GET friends`: 401 means it is there, 404 that it is not), so the answer
/// can never end anyone's session. Offline, the last answer stands.
final friendsBackendLiveProvider = FutureProvider<bool>((ref) async {
  final cache = ref.watch(cacheServiceProvider);
  const key = 'friends_backend_live';
  final last = cache.getPreference<Object?>(key, null) == true;
  final live = await probeFriendsBackend(
    HttpService(baseUrl: AppURL.baseUrl),
    fallback: last,
  );
  if (live != last) cache.cachePreference(key, live);
  return live;
});

/// See [friendsBackendLiveProvider].
Future<bool> probeFriendsBackend(
  HttpService http, {
  required bool fallback,
}) async {
  try {
    await http.getRequest('friends');
    return true;
  } on DioException catch (error) {
    return switch (error.response?.statusCode) {
      401 || 403 => true,
      404 => false,
      _ => fallback,
    };
  } catch (_) {
    return fallback;
  }
}

/// See [FriendsMode].
final friendsModeProvider = Provider<FriendsMode>((ref) {
  if (debugFriendsModeOverride case final mode?) return mode;
  final release = !kDebugMode || debugFriendsAsRelease;
  if (release && !kFriendsEnabled) return FriendsMode.off;
  final live =
      ref.watch(friendsBackendLiveProvider).valueOrNull ??
      ref
              .watch(cacheServiceProvider)
              .getPreference<Object?>('friends_backend_live', null) ==
          true;
  if (!live && release) return FriendsMode.off;
  if (ref.watch(friendsMemberIdProvider) == null) return FriendsMode.signedOut;
  return live ? FriendsMode.live : FriendsMode.sample;
});

/// Whether Friends opens: More's tile, Send to friends, and People You May
/// Know on Home.
final friendsEnabledProvider = Provider<bool>(
  (ref) => ref.watch(friendsModeProvider) != FriendsMode.off,
);

/// Whether a signed-in member has Friends: Send to friends, sharing notes,
/// suggestions, and friends' notes. False for guests.
final friendsActiveProvider = Provider<bool>((ref) {
  if (!ref.watch(friendsEnabledProvider)) return false;
  final mode = ref.watch(friendsModeProvider);
  return mode == FriendsMode.live || mode == FriendsMode.sample;
});

/// An invite code from a link opened while signed out, kept until the
/// member has an account and opens Friends.
const String kPendingInviteKey = 'friends_pending_invite';

/// Whether Friends shows sample people (labelled), not real ones.
final friendsSampleDataProvider = Provider<bool>(
  (ref) => ref.watch(friendsModeProvider) == FriendsMode.sample,
);

/// Where setting up the app goes next: once per account, for a member who
/// is signed in while Friends is on, the "Finding friends" step; otherwise
/// Home.
final setupNextPathProvider = Provider<String>((ref) {
  // Release builds have Friends off (see kFriendsEnabled), so they go
  // straight to Home; the Friends privacy step only shows where Friends is on.
  final member = ref.watch(friendsMemberIdProvider);
  final mode = ref.watch(friendsModeProvider);
  if (member == null ||
      mode == FriendsMode.off ||
      mode == FriendsMode.signedOut) {
    return '/home';
  }
  final asked = ref
      .watch(cacheServiceProvider)
      .getPreference<Object?>(friendsPrivacyAskedKey(member), null);
  return asked == true ? '/home' : '/friends-privacy';
});

/// Preference set once [member] has seen the "Finding friends" step.
String friendsPrivacyAskedKey(String member) => 'friends_privacy_asked.$member';

/// The member's friends: the Kharis API's when live, sample people in debug
/// builds until then.
final friendsRepositoryProvider = Provider<FriendsRepository>((ref) {
  final mode = ref.watch(friendsModeProvider);
  final member = ref.watch(friendsMemberIdProvider);
  final cache = ref.watch(cacheServiceProvider);
  if (mode == FriendsMode.live && member != null) {
    final repository = ApiFriendsRepository(
      ref.watch(friendsApiProvider),
      cache,
      memberId: member,
    );
    unawaited(repository.refresh());
    return repository;
  }
  final sample = mode == FriendsMode.sample;
  final clock = ref.watch(clockProvider);
  final repository = LocalFriendsRepository(
    cache,
    directory: sample ? kSampleDirectory : const {},
    clock: clock,
  );
  if (sample && repository.isEmpty) seedSampleFriends(repository, clock());
  return repository;
});

/// Finding people: the Kharis API's when live, sample people otherwise.
final friendDiscoveryProvider = Provider<FriendDiscovery>((ref) {
  return switch (ref.watch(friendsModeProvider)) {
    FriendsMode.live => ApiFriendDiscovery(ref.watch(friendsApiProvider)),
    FriendsMode.sample => SampleFriendDiscovery(kSampleSuggestions),
    FriendsMode.signedOut || FriendsMode.off => SampleFriendDiscovery(const []),
  };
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
      if (ref.watch(friendsModeProvider) == FriendsMode.live) {
        final shared =
            ref
                .watch(
                  sharedNotesProvider((
                    messageId: messageId,
                    book: null,
                    chapter: null,
                    friendId: null,
                  )),
                )
                .valueOrNull ??
            const [];
        return [
          for (final (:friend, :note) in shared)
            for (final moment in notepadMoments([
              Note(
                id: note.id,
                sermonId: note.messageId,
                positionMs: note.positionMs,
                body: note.body,
                createdAt: note.createdAt ?? note.updatedAt,
                updatedAt: note.updatedAt,
              ),
            ]))
              if (moment.text.isNotEmpty)
                (
                  friend,
                  FriendMessageNote(
                    friendId: friend.id,
                    at: moment.position,
                    text: moment.text,
                  ),
                ),
        ];
      }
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
      if (ref.watch(friendsModeProvider) == FriendsMode.live) {
        final shared =
            ref
                .watch(
                  sharedNotesProvider((
                    messageId: null,
                    book: chapter.book,
                    chapter: chapter.chapter,
                    friendId: null,
                  )),
                )
                .valueOrNull ??
            const [];
        final byVerse = <int, List<(Friend, String)>>{};
        for (final (:friend, :note) in shared) {
          if (note.verse case final verse?) {
            (byVerse[verse] ??= []).add((friend, note.body));
          }
        }
        return byVerse;
      }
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
    required this.at,
  });

  final Friend friend;

  /// When it was written or last edited: newest are listed first.
  final DateTime at;

  /// "John 3:16", or the message's title and the moment: "Faith · 3:10".
  final String title;
  final String text;

  /// Where it opens: the verse in the reader, or the message at the moment.
  final String path;
  final bool isVerse;
}

/// Every note friends wrote on verses and messages, or only [friendId]'s,
/// newest first. Sample notes until the friends backend exists: the verse
/// notes sit in [kSampleVerseNoteChapters], the message notes on the newest
/// message.
final friendNotesProvider = Provider.family<List<FriendNoteItem>, String?>((
  ref,
  friendId,
) {
  if (ref.watch(friendsModeProvider) == FriendsMode.live) {
    return liveFriendNoteItems(
      ref
              .watch(
                sharedNotesProvider((
                  messageId: null,
                  book: null,
                  chapter: null,
                  friendId: friendId,
                )),
              )
              .valueOrNull ??
          const [],
    );
  }
  if (!ref.watch(friendsEnabledProvider) ||
      !ref.watch(friendsSampleDataProvider)) {
    return const [];
  }
  final friends = {for (final f in ref.watch(friendsProvider)) f.id: f};
  bool wanted(String id) =>
      friends.containsKey(id) && (friendId == null || id == friendId);
  final items = <FriendNoteItem>[];
  // Sample notes have no dates of their own: a few hours apart, from now.
  final now = ref.watch(clockProvider)();
  DateTime next() => now.subtract(Duration(hours: 5 * items.length + 1));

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
          at: next(),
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
          at: next(),
        ),
      );
    }
  }
  return items..sort((a, b) => b.at.compareTo(a.at));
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

/// Friends' shared notes as Friends lists them, newest first: a verse note
/// opens the verse, a message note opens the message at its first moment.
List<FriendNoteItem> liveFriendNoteItems(List<SharedNote> shared) {
  final items = <FriendNoteItem>[];
  for (final (:friend, :note) in shared) {
    if (note.kind == 'verse' &&
        note.book != null &&
        note.chapter != null &&
        note.verse != null) {
      final at = VerseRef(note.book!, note.chapter!, note.verse!);
      items.add(
        FriendNoteItem(
          friend: friend,
          title: at.reference,
          text: note.body,
          path: bibleReaderPath(at.location, openVerse: true),
          isVerse: true,
          at: note.updatedAt.toLocal(),
        ),
      );
    } else if (note.messageId case final messageId?) {
      final moments = notepadMoments([
        Note(
          id: note.id,
          sermonId: messageId,
          positionMs: note.positionMs,
          body: note.body,
          createdAt: note.createdAt ?? note.updatedAt,
          updatedAt: note.updatedAt,
        ),
      ]);
      final first = moments.firstOrNull;
      final link = AppLinks.message(messageId, at: first?.position);
      items.add(
        FriendNoteItem(
          friend: friend,
          title: note.messageTitle ?? 'A message',
          text: first?.text.isNotEmpty == true ? first!.text : note.body,
          path: Uri(
            path: link.path,
            query: link.query.isEmpty ? null : link.query,
          ).toString(),
          isVerse: false,
          at: note.updatedAt.toLocal(),
        ),
      );
    }
  }
  return items..sort((a, b) => b.at.compareTo(a.at));
}
