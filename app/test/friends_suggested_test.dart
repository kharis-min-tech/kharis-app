import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/friends/data/device_contacts.dart';
import 'package:kharis_app/features/friends/data/friend_discovery.dart';
import 'package:kharis_app/features/friends/data/friend_models.dart';
import 'package:kharis_app/features/friends/data/friends_repository.dart';
import 'package:kharis_app/features/friends/presentation/screens/find_friends_screen.dart';
import 'package:kharis_app/features/friends/presentation/screens/friends_privacy_screen.dart';
import 'package:kharis_app/features/friends/presentation/screens/friends_screen.dart';
import 'package:kharis_app/features/friends/presentation/widgets/suggested_for_you.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/friends/providers/friends_sync.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_cache_service.dart';

/// Discovery that records what the screens asked for.
class _Discovery extends SampleFriendDiscovery {
  _Discovery(super.people);

  final dismissed = <String>[];
  final seenBatches = <List<String>>[];
  final searches = <String>[];

  @override
  Future<void> dismiss(String userId) async {
    dismissed.add(userId);
    await super.dismiss(userId);
  }

  @override
  Future<void> seen(List<String> userIds) async => seenBatches.add(userIds);

  @override
  Future<CandidatePage> search(String query, {String? cursor}) {
    searches.add(query);
    return super.search(query, cursor: cursor);
  }
}

/// Sample friends that take a request from anyone.
class _Friends extends LocalFriendsRepository {
  _Friends() : super(FakeCacheService());

  final requested = <String>[];

  @override
  Future<AddFriendResult> requestUser(String userId) async {
    requested.add(userId);
    return AddFriendResult.sent;
  }
}

/// The phone's contacts, allowed or not.
class _Contacts extends DeviceContacts {
  _Contacts(this.status);

  ContactsAccess status;
  int requests = 0;

  @override
  Future<ContactsAccess> access() async => status;

  @override
  Future<ContactsAccess> request() async {
    requests++;
    return status = ContactsAccess.granted;
  }

  @override
  Future<ContactDetails> read() async =>
      (phones: ['07700 900123'], emails: ['a@b.org']);
}

final _people = List.generate(
  14,
  (i) => FriendCandidate(
    id: 'p$i',
    name: 'Person$i Sample',
    branch: 'Kharis London',
    reason: i == 1 ? SuggestionReason.contacts : SuggestionReason.mutual,
    mutualCount: 1,
    mutualNames: const ['Ade'],
  ),
);

void main() {
  late _Discovery discovery;
  late _Contacts contacts;
  late _Friends friends;

  setUp(() {
    discovery = _Discovery(_people);
    contacts = _Contacts(ContactsAccess.notAsked);
    friends = _Friends();
  });

  Widget host(Widget child, {FriendsMode mode = FriendsMode.sample}) =>
      ProviderScope(
        overrides: [
          friendsModeProvider.overrideWithValue(mode),
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
          friendDiscoveryProvider.overrideWithValue(discovery),
          deviceContactsProvider.overrideWithValue(contacts),
          if (mode == FriendsMode.sample)
            friendsRepositoryProvider.overrideWithValue(friends),
        ],
        child: MaterialApp(theme: KharisTheme.light(), home: child),
      );

  group('Suggested for you', () {
    testWidgets('cards show the reason and that they are sample people', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const Scaffold(body: SuggestedForYou(showSeeAll: false))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Suggested for you'), findsOneWidget);
      expect(find.text('Person0 Sample'), findsOneWidget);
      expect(find.text('Friends with Ade'), findsWidgets);
      expect(find.text('From your contacts'), findsOneWidget);
      expect(find.text('Sample'), findsWidgets);

      // The cards that were on screen are reported together, once.
      await tester.pump(const Duration(seconds: 3));
      expect(discovery.seenBatches, hasLength(1));
      expect(discovery.seenBatches.single, contains('p0'));
    });

    testWidgets('Add leaves the card saying Requested; the cross removes it', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const Scaffold(body: SuggestedForYou(showSeeAll: false))),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('suggestion-add-p0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('suggestion-requested-p0')), findsOneWidget);
      expect(friends.requested, ['p0']);

      await tester.tap(find.byKey(const Key('suggestion-dismiss-p2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('suggestion-p2')), findsNothing);
      expect(discovery.dismissed, ['p2']);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('scrolling to the end loads more, without end', (tester) async {
      await tester.pumpWidget(
        host(const Scaffold(body: SuggestedForYou(showSeeAll: false))),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('suggestion-p12')), findsNothing);

      await tester.dragUntilVisible(
        find.byKey(const Key('suggestion-p13')),
        find.byKey(const Key('suggested-for-you-list')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('suggestion-p13')), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('nothing for guests, or while Friends is off', (tester) async {
      for (final mode in [FriendsMode.signedOut, FriendsMode.off]) {
        await tester.pumpWidget(
          host(const Scaffold(body: SuggestedForYou()), mode: mode),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suggested-for-you')), findsNothing);
      }
    });

    testWidgets('fits at the largest text size', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            friendsModeProvider.overrideWithValue(FriendsMode.sample),
            cacheServiceProvider.overrideWithValue(FakeCacheService()),
            friendDiscoveryProvider.overrideWithValue(discovery),
          ],
          child: MaterialApp(
            theme: KharisTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const Scaffold(body: SuggestedForYou(showSeeAll: false)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('Friends', () {
    testWidgets('a guest is asked to create an account', (tester) async {
      await tester.pumpWidget(
        host(const FriendsScreen(), mode: FriendsMode.signedOut),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('friends-signed-out')), findsOneWidget);
      expect(find.text('Create an account'), findsOneWidget);
    });

    testWidgets('sample people are labelled as sample data', (tester) async {
      await tester.pumpWidget(host(const FriendsScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('friends-sample-banner')), findsOneWidget);
      expect(find.textContaining("aren't real"), findsOneWidget);
      expect(find.text('Ade Sample'), findsNothing, reason: 'none seeded');
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('no banner once the people are real', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            friendsModeProvider.overrideWithValue(FriendsMode.sample),
            friendsSampleDataProvider.overrideWithValue(false),
            cacheServiceProvider.overrideWithValue(FakeCacheService()),
            friendDiscoveryProvider.overrideWithValue(discovery),
          ],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const FriendsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('friends-sample-banner')), findsNothing);
      expect(find.text('Sample'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('Find friends', () {
    testWidgets('search waits for a pause in typing, from one letter', (
      tester,
    ) async {
      await tester.pumpWidget(host(const FindFriendsScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('find-friends-search')),
          matching: find.byType(EditableText),
        ),
        'P',
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(discovery.searches, isEmpty);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(discovery.searches, ['P']);
      expect(find.byKey(const Key('find-friends-results')), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('find-friends-search')),
          matching: find.byType(EditableText),
        ),
        'Nobody',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('find-friends-none')), findsOneWidget);
    });

    testWidgets('contacts: asks for access, then shows who is on Kharis', (
      tester,
    ) async {
      await tester.pumpWidget(host(const FindFriendsScreen()));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('find-friends-contacts-connect')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('find-friends-contacts-allow')));
      await tester.pumpAndSettle();
      expect(contacts.requests, 1);
      expect(find.byKey(const Key('find-friends-contact-p1')), findsOneWidget);
      expect(find.text('In your contacts'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('blocked contacts access points to Settings', (tester) async {
      contacts.status = ContactsAccess.blocked;
      await tester.pumpWidget(host(const FindFriendsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Open Settings'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('Friends privacy', () {
    testWidgets('findability is everyone, my branch or no one', (tester) async {
      await tester.pumpWidget(host(const FriendsPrivacyScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Everyone'), findsOneWidget);
      expect(find.text('My branch'), findsOneWidget);
      expect(find.text('No one'), findsOneWidget);
      expect(find.text('Share my progress with friends'), findsOneWidget);

      await tester.tap(find.byKey(const Key('friends-findability-no_one')));
      await tester.pumpAndSettle();
      final selected = tester.widget<KOptionCard>(
        find.byKey(const Key('friends-findability-no_one')),
      );
      expect(selected.selected, isTrue);
    });

    testWidgets('in setup it asks only who can find them', (tester) async {
      await tester.pumpWidget(host(const FriendsPrivacyScreen(setup: true)));
      await tester.pumpAndSettle();
      expect(find.text('Share my progress with friends'), findsNothing);
      // Below Suggested for you.
      await tester.scrollUntilVisible(
        find.byKey(const Key('friends-privacy-continue')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('friends-privacy-continue')), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  test('setup shows "Finding friends" once per account', () {
    final cache = FakeCacheService();
    ProviderContainer container() => ProviderContainer(
      overrides: [
        friendsModeProvider.overrideWithValue(FriendsMode.live),
        friendsMemberIdProvider.overrideWithValue('m1'),
        cacheServiceProvider.overrideWithValue(cache),
      ],
    );
    expect(container().read(setupNextPathProvider), '/friends-privacy');
    cache.cachePreference(friendsPrivacyAskedKey('m1'), true);
    expect(container().read(setupNextPathProvider), '/home');

    final guest = ProviderContainer(
      overrides: [
        friendsModeProvider.overrideWithValue(FriendsMode.live),
        friendsMemberIdProvider.overrideWithValue(null),
        cacheServiceProvider.overrideWithValue(FakeCacheService()),
      ],
    );
    expect(guest.read(setupNextPathProvider), '/home');
  });
}
