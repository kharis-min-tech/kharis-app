import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/friends/data/friend_models.dart';
import 'package:kharis_app/features/friends/data/friends_repository.dart';
import 'package:kharis_app/features/friends/presentation/friend_routes.dart';
import 'package:kharis_app/features/friends/presentation/screens/friends_screen.dart';
import 'package:kharis_app/features/friends/presentation/screens/invite_landing_screen.dart';
import 'package:kharis_app/features/friends/presentation/widgets/friend_notes.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_cache_service.dart';

/// Sample friends whose code requests are recorded.
class _Friends extends LocalFriendsRepository {
  _Friends(super.cache);

  final codes = <String>[];

  @override
  String get myCode => 'KH-MYCODE';

  @override
  Future<AddFriendResult> sendRequest(String code) async {
    codes.add(code);
    return AddFriendResult.sent;
  }
}

FriendNoteItem _note(int i, DateTime at) => FriendNoteItem(
  friend: Friend(
    id: 'f$i',
    name: 'Friend$i Sample',
    status: FriendStatus.friend,
    since: DateTime(2026),
  ),
  title: 'John 3:$i',
  text: 'Note $i',
  path: '/bible',
  isVerse: true,
  at: at,
);

void main() {
  late FakeCacheService cache;
  late _Friends friends;

  setUp(() {
    cache = FakeCacheService();
    friends = _Friends(cache);
  });

  Widget host(Widget child, {FriendsMode mode = FriendsMode.sample}) =>
      ProviderScope(
        overrides: [
          friendsModeProvider.overrideWithValue(mode),
          cacheServiceProvider.overrideWithValue(cache),
          friendsRepositoryProvider.overrideWithValue(friends),
        ],
        child: MaterialApp(theme: KharisTheme.light(), home: child),
      );

  testWidgets('a guest: Create an account or Log in, nothing else', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const FriendsScreen(), mode: FriendsMode.signedOut),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('friends-create-account')), findsOneWidget);
    expect(find.byKey(const Key('friends-log-in')), findsOneWidget);
    expect(find.byKey(const Key('suggested-for-you')), findsNothing);
    expect(find.byKey(const Key('friends-invite-card')), findsNothing);
  });

  testWidgets('a guest opening an invite link keeps it for after sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const FriendsScreen(inviteCode: 'KH-GRACE1'),
        mode: FriendsMode.signedOut,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('accept your friend'), findsOneWidget);
    expect(cache.getPreference<Object?>(kPendingInviteKey, null), 'KH-GRACE1');
    expect(friends.codes, isEmpty);
  });

  testWidgets('once signed in, the kept invite offers to send the request', (
    tester,
  ) async {
    cache.cachePreference(kPendingInviteKey, 'KH-GRACE1');
    await tester.pumpWidget(host(const FriendsScreen()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invite-send')), findsOneWidget);
    expect(cache.getPreference<Object?>(kPendingInviteKey, null), isNull);

    await tester.tap(find.byKey(const Key('invite-send')));
    await tester.pumpAndSettle();
    expect(friends.codes, ['KH-GRACE1']);
    expect(find.textContaining('Request sent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Friends ends with the invite link, and no code to type', (
    tester,
  ) async {
    await tester.pumpWidget(host(const FriendsScreen()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('friends-invite-card')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('friends-invite-share')), findsOneWidget);
    expect(find.byKey(const Key('friends-invite-copy')), findsOneWidget);
    expect(find.byKey(const Key('add-friend-code')), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  test('the invite text is the link, without a code to type', () {
    expect(
      friendInviteText('KH-ABC123'),
      'Add me as a friend on the Kharis app so we can read the Bible '
      'together: https://kharis-app-47c49.web.app/f/KH-ABC123',
    );
  });

  group('invite page in a browser', () {
    Widget page(TargetPlatform platform) => MaterialApp(
      theme: KharisTheme.light(),
      home: InviteLandingScreen(
        code: 'KH-ABC123',
        platform: platform,
        landed: Uri.parse('https://kharis-app-47c49.web.app/f/KH-ABC123'),
      ),
    );

    testWidgets('Android gets Google Play', (tester) async {
      await tester.pumpWidget(page(TargetPlatform.android));
      expect(find.byKey(const Key('invite-landing-play')), findsOneWidget);
      expect(
        find.byKey(const Key('invite-landing-app-store-search')),
        findsNothing,
      );
    });

    testWidgets('iPhone gets the App Store', (tester) async {
      await tester.pumpWidget(page(TargetPlatform.iOS));
      expect(find.byKey(const Key('invite-landing-play')), findsNothing);
      // No App Store id yet: it says to search for the app.
      expect(
        find.byKey(const Key('invite-landing-app-store-search')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('invite-landing-open')), findsOneWidget);
    });
  });

  group("friends' notes", () {
    Widget feed(List<FriendNoteItem> notes) => MaterialApp(
      theme: KharisTheme.light(),
      home: Scaffold(
        body: ListView(children: [FriendNotesFeed(notes: notes)]),
      ),
    );

    testWidgets('four show in full', (tester) async {
      await tester.pumpWidget(
        feed([for (var i = 0; i < 4; i++) _note(i, DateTime(2026, 12, i + 1))]),
      );
      expect(find.byKey(const Key('friends-notes-scroll')), findsNothing);
      expect(find.byKey(const Key('friends-note-3')), findsOneWidget);
    });

    testWidgets('past four, the rest scroll', (tester) async {
      await tester.pumpWidget(
        feed([for (var i = 0; i < 9; i++) _note(i, DateTime(2026, 12, i + 1))]),
      );
      expect(find.byKey(const Key('friends-notes-scroll')), findsOneWidget);
      expect(
        find.byKey(const Key('friends-note-8')).hitTestable(),
        findsNothing,
      );
      await tester.drag(
        find.byKey(const Key('friends-notes-scroll')),
        const Offset(0, -800),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('friends-note-8')).hitTestable(),
        findsOneWidget,
      );
    });
  });

  testWidgets('guests see no sample friends’ notes', (tester) async {
    late List<FriendNoteItem> notes;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          friendsModeProvider.overrideWithValue(FriendsMode.signedOut),
          cacheServiceProvider.overrideWithValue(cache),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            notes = ref.watch(friendNotesProvider(null));
            return const SizedBox();
          },
        ),
      ),
    );
    expect(notes, isEmpty);
  });
}
