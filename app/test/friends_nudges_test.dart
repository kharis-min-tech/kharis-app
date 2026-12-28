import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/friends/data/friend_models.dart';
import 'package:kharis_app/features/friends/data/nudges.dart';
import 'package:kharis_app/features/friends/presentation/screens/friend_screen.dart';
import 'package:kharis_app/features/friends/presentation/widgets/nudge_inbox_actions.dart';
import 'package:kharis_app/features/friends/presentation/widgets/nudge_widgets.dart';
import 'package:kharis_app/features/friends/providers/friends_notes.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/friends/providers/nudges_providers.dart';
import 'package:kharis_app/features/home/data/inbox_repository.dart';
import 'package:kharis_app/features/home/data/verse_marks_repository.dart';
import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/notes/data/note_server_sync.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_cache_service.dart';

/// Records nudges instead of sending them.
class _Api extends NudgesApi {
  final sent = <(String, String)>[];
  Object? refuse;

  @override
  Future<Response> send({
    required String friendId,
    required String preset,
  }) async {
    if (refuse case final error?) throw error;
    sent.add((friendId, preset));
    return Response(requestOptions: RequestOptions(), statusCode: 201);
  }
}

/// Progress for one friend, as the API would say.
class _Progress extends FriendProgressNotifier {
  _Progress(this.value);

  final Map<String, FriendProgress> value;

  @override
  Future<Map<String, FriendProgress>> build() async => value;
}

final _ade = Friend(
  id: 'f-ade',
  name: 'Ade Bello',
  status: FriendStatus.friend,
  since: _since,
);
final _since = DateTime.utc(2026);

const _message = Sermon(
  id: 'latest',
  title: 'Faith over fear',
  speaker: 'Pastor D',
  audioUrl: 'https://cdn/latest.mp3',
);
const _older = Sermon(
  id: 'older',
  title: 'Grace',
  speaker: 'Pastor D',
  audioUrl: 'https://cdn/older.mp3',
);

ServerNote _note(
  String id,
  String body,
  DateTime at, {
  String kind = 'message',
}) =>
    ServerNote(id: id, kind: kind, body: body, updatedAt: at, messageId: 'm1');

void main() {
  group('presets', () {
    test('only what is left for them today', () {
      List<String> ids({required bool read, required bool listened}) => [
        for (final p in presetsFor(
          kNudgePresets,
          read: read,
          listened: listened,
        ))
          p.id,
      ];
      expect(ids(read: false, listened: false), [
        'reading-1',
        'reading-2',
        'reading-3',
        'message-1',
        'message-2',
        'both-1',
      ]);
      expect(ids(read: true, listened: false), ['message-1', 'message-2']);
      expect(ids(read: false, listened: true), [
        'reading-1',
        'reading-2',
        'reading-3',
      ]);
      expect(ids(read: true, listened: true), isEmpty);
    });

    test('one tap picks the phrase for what is left', () {
      FriendProgress p({required bool read, required bool listened}) =>
          FriendProgress(
            friendId: 'f',
            read: read,
            listened: listened,
            canNudge: true,
          );
      expect(nudgePresetFor(p(read: false, listened: false))!.id, 'both-1');
      expect(nudgePresetFor(p(read: false, listened: true))!.id, 'reading-1');
      expect(nudgePresetFor(p(read: true, listened: false))!.id, 'message-1');
      expect(nudgePresetFor(p(read: true, listened: true)), isNull);
    });

    test('progress from the API', () {
      final p = FriendProgress.fromApi({
        'friendId': 'f1',
        'read': true,
        'listened': false,
        'canNudge': true,
      })!;
      expect(
        [p.read, p.listened, p.canNudge, p.nudgedByMe],
        [true, false, true, false],
      );
      expect(FriendProgress.fromApi({'read': true}), isNull);
    });
  });

  group('listening to the latest message', () {
    test('counts only the latest, once a day, and not seeks', () {
      var now = DateTime(2026, 12, 28, 9);
      final days = <String?>[];
      final tracker = LatestListenTracker(
        latest: () => _message,
        clock: () => now,
      )..reached.addListener(() {});
      tracker.reached.addListener(() => days.add(tracker.reached.value));

      // An older message does not count.
      for (var s = 0; s < 120; s += 10) {
        tracker.record(_older, Duration(seconds: s), Duration(seconds: s + 10));
      }
      expect(days, isEmpty);

      // A seek (a jump of minutes) does not count.
      tracker.record(_message, Duration.zero, const Duration(minutes: 5));
      expect(days, isEmpty);

      for (var s = 0; s < 60; s += 10) {
        tracker.record(
          _message,
          Duration(seconds: s),
          Duration(seconds: s + 10),
        );
      }
      expect(days, ['2026-12-28']);
      tracker.record(
        _message,
        const Duration(seconds: 60),
        const Duration(seconds: 70),
      );
      expect(days, hasLength(1), reason: 'once a day');

      now = DateTime(2026, 12, 29, 9);
      for (var s = 0; s < 60; s += 10) {
        tracker.record(
          _message,
          Duration(seconds: s),
          Duration(seconds: s + 10),
        );
      }
      expect(days, ['2026-12-28', '2026-12-29']);
    });
  });

  group('notes on the server', () {
    late Map<String, ServerNote> phone;
    late Map<String, ServerNote> server;
    late List<String> saved;
    late List<String> removed;
    String? synced;

    NoteServerSync sync() => NoteServerSync(
      readLocal: () => phone.values.toList(),
      writeLocal: (n) async => phone[n.id] = n,
      deleteLocal: (id) async => phone.remove(id),
      fetch: () async => server.values.toList(),
      save: (n) async {
        saved.add(n.id);
        server[n.id] = n;
      },
      remove: (id) async {
        removed.add(id);
        server.remove(id);
      },
      load: () => synced,
      store: (json) => synced = json,
    );

    setUp(() {
      phone = {};
      server = {};
      saved = [];
      removed = [];
      synced = null;
    });

    test('a first sync sends everything on the phone, once', () async {
      phone['a'] = _note('a', 'My notes', DateTime(2026, 12, 1));
      final s = sync();
      await s.pull();
      await s.push();
      expect(saved, ['a']);
      expect(server.keys, ['a']);
    });

    test('a newer copy comes down; a newer phone copy goes up', () async {
      phone['a'] = _note('a', 'old words', DateTime(2026, 12, 1));
      phone['b'] = _note('b', 'edited here', DateTime(2026, 12, 9));
      server['a'] = _note('a', 'edited elsewhere', DateTime(2026, 12, 5));
      server['b'] = _note('b', 'older there', DateTime(2026, 12, 2));
      await sync().pull();
      expect(phone['a']!.body, 'edited elsewhere');
      expect(server['b']!.body, 'edited here');
      expect(saved, ['b']);
    });

    test('deleted on one side, deleted on the other', () async {
      phone['a'] = _note('a', 'keep', DateTime(2026, 12, 1));
      phone['b'] = _note('b', 'gone soon', DateTime(2026, 12, 1));
      final s = sync();
      await s.pull();

      // Deleted on this phone: deleted on the server.
      phone.remove('b');
      await s.push();
      expect(removed, ['b']);

      // Deleted on another phone: deleted here.
      server.remove('a');
      await s.pull();
      expect(phone, isEmpty);
    });

    test('a failure is tried again next time', () async {
      phone['a'] = _note('a', 'x', DateTime(2026, 12, 1));
      var fail = true;
      final s = NoteServerSync(
        readLocal: () => phone.values.toList(),
        writeLocal: (n) async => phone[n.id] = n,
        deleteLocal: (id) async => phone.remove(id),
        fetch: () async => const [],
        save: (n) async {
          if (fail) throw Exception('offline');
          saved.add(n.id);
        },
        remove: (_) async {},
        load: () => synced,
        store: (json) => synced = json,
      );
      await s.push();
      fail = false;
      await s.push();
      expect(saved, ['a']);
    });

    test('notes keep their app ids; verse notes are verse.BOOK.C.V', () {
      final verse = VerseNote(
        ref: const VerseRef('JHN', 3, 16),
        body: 'Loved',
        text: 'For God so loved',
        version: 'KJV',
        createdAt: DateTime(2026, 12),
        updatedAt: DateTime(2026, 12, 2),
      );
      final server = serverNoteOfVerse(verse);
      expect(server.id, 'verse.JHN.3.16');
      expect(verseOfNoteId(server.id), const VerseRef('JHN', 3, 16));
      expect(verseOfNoteId('abc'), isNull);
      expect(server.toApi()['book'], 'JHN');

      final pad = serverNoteOf(
        Note(
          id: 'n1',
          sermonId: 'yt_x',
          body: '[1:00] Grace',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      expect([pad.kind, pad.messageId], ['message', 'yt_x']);
      expect(
        ServerNote.fromApi(
          jsonDecode(jsonEncode({'id': 'n1', ...pad.toApi()})),
        )!.fingerprint,
        pad.fingerprint,
      );
    });
  });

  group('nudging', () {
    late _Api api;

    Widget host(FriendProgress progress) => ProviderScope(
      overrides: [
        friendsModeProvider.overrideWithValue(FriendsMode.live),
        cacheServiceProvider.overrideWithValue(FakeCacheService()),
        nudgesApiProvider.overrideWithValue(api),
        nudgeOptionsProvider.overrideWith(
          (ref) async => (presets: kNudgePresets, replies: kNudgeReplies),
        ),
        friendProgressProvider.overrideWith(
          () => _Progress({_ade.id: progress}),
        ),
      ],
      child: MaterialApp(
        theme: KharisTheme.light(),
        home: Scaffold(body: FriendTodayCard(friend: _ade)),
      ),
    );

    setUp(() => api = _Api());

    testWidgets('one tap sends the set phrase for what is left, then says so', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const FriendProgress(
            friendId: 'f-ade',
            read: true,
            listened: false,
            canNudge: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("Read today's passage"), findsOneWidget);
      expect(
        find.text("Hasn't listened to the latest message"),
        findsOneWidget,
      );
      expect(
        find.text(
          'Sends \u201cHave you listened to the latest message yet? 🎧\u201d',
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('friend-nudge')));
      await tester.pumpAndSettle();
      expect(api.sent, [('f-ade', 'message-1')]);
      expect(find.text('Nudged Ade'), findsOneWidget);
      expect(find.byKey(const Key('friend-nudge')), findsNothing);
      expect(find.byKey(const Key('friend-nudged')), findsOneWidget);
    });

    testWidgets('no button once they have had a nudge today', (tester) async {
      await tester.pumpWidget(
        host(
          const FriendProgress(
            friendId: 'f-ade',
            read: false,
            listened: false,
            canNudge: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('friend-today')), findsOneWidget);
      expect(find.byKey(const Key('friend-nudge')), findsNothing);
    });

    testWidgets('a refusal is shown', (tester) async {
      api.refuse = DioException(
        requestOptions: RequestOptions(),
        response: Response(
          requestOptions: RequestOptions(),
          statusCode: 409,
          data: {
            'status': false,
            'message': 'They have already had a nudge today',
          },
        ),
      );
      await tester.pumpWidget(
        host(
          const FriendProgress(
            friendId: 'f-ade',
            read: false,
            listened: true,
            canNudge: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('friend-nudge')));
      await tester.pumpAndSettle();
      expect(find.text('They have already had a nudge today'), findsOneWidget);
      expect(find.byKey(const Key('friend-nudge')), findsOneWidget);
    });
  });

  testWidgets('a nudge in the inbox: go and do it, or reply in one tap', (
    tester,
  ) async {
    final replies = <(String, String)>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          friendsModeProvider.overrideWithValue(FriendsMode.live),
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
          nudgeOptionsProvider.overrideWith(
            (ref) async => (presets: kNudgePresets, replies: kNudgeReplies),
          ),
          nudgeReplierProvider.overrideWithValue(
            (id, reply) async => replies.add((id, reply)),
          ),
        ],
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: Scaffold(
            body: NudgeInboxActions(
              item: InboxItem(
                id: 'i1',
                title: 'Ade nudged you',
                body: "Today's reading and the latest message are waiting",
                isRead: false,
                createdAt: DateTime(2026, 12, 28),
                type: 'nudge',
                payload: const {'nudgeId': 'n1', 'kind': 'both'},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nudge-open-reading')), findsOneWidget);
    expect(find.byKey(const Key('nudge-open-message')), findsOneWidget);

    await tester.tap(find.byKey(const Key('nudge-reply-thanks')));
    await tester.pumpAndSettle();
    expect(replies, [('n1', 'thanks')]);
    expect(find.byKey(const Key('nudge-replied')), findsOneWidget);
    expect(find.byKey(const Key('nudge-reply-on_it')), findsNothing);
  });

  test('inbox items keep their payload', () {
    final item = InboxItem.fromApi({
      'id': 'i1',
      'title': 'Ade nudged you',
      'type': 'nudge',
      'payload': {'nudgeId': 'n1', 'kind': 'reading'},
    })!;
    expect(item.payload['nudgeId'], 'n1');
    expect(item.copyWith(isRead: true).payload['kind'], 'reading');
    expect(InboxItem.fromApi({'id': 'x'})!.payload, isEmpty);
  });

  testWidgets(
    "a friend's page: their day and one-tap Nudge, no encouragement",
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            friendsModeProvider.overrideWithValue(FriendsMode.sample),
            cacheServiceProvider.overrideWithValue(FakeCacheService()),
          ],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const FriendScreen(friendId: 'sample-esther'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('friend-today')), findsOneWidget);
      expect(find.text("Hasn't read today's passage"), findsOneWidget);
      expect(
        find.text("Hasn't listened to the latest message"),
        findsOneWidget,
      );
      expect(find.byKey(const Key('friend-note')), findsNothing);
      expect(find.text('Shared'), findsNothing);
      expect(find.textContaining('encouragement'), findsNothing);

      await tester.tap(find.byKey(const Key('friend-nudge')));
      await tester.pumpAndSettle();
      expect(find.textContaining('was not really nudged'), findsOneWidget);
      expect(find.byKey(const Key('friend-nudged')), findsOneWidget);
    },
  );
}
