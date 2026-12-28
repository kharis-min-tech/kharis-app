import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/friends/data/friend_discovery.dart';
import 'package:kharis_app/features/friends/data/friend_models.dart';
import 'package:kharis_app/features/friends/data/nudges.dart';
import 'package:kharis_app/features/friends/presentation/screens/friends_privacy_screen.dart';
import 'package:kharis_app/features/friends/presentation/widgets/nudge_widgets.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/friends/providers/nudges_providers.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_cache_service.dart';

/// Records mutes instead of sending them.
class _Api extends NudgesApi {
  final calls = <String>[];
  bool fail = false;

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> mutes() async => _ok({
    'userIds': ['f-esther'],
  });

  @override
  Future<Response> mute(String userId) async {
    if (fail) throw DioException(requestOptions: RequestOptions());
    calls.add('mute $userId');
    return _ok(null);
  }

  @override
  Future<Response> unmute(String userId) async {
    calls.add('unmute $userId');
    return _ok(null);
  }
}

final _ade = Friend(
  id: 'f-ade',
  name: 'Ade Bello',
  status: FriendStatus.friend,
  since: DateTime(2026),
);

void main() {
  late _Api api;
  late FakeCacheService cache;

  setUp(() {
    api = _Api();
    cache = FakeCacheService();
  });

  Widget host(Widget child, {FriendsMode mode = FriendsMode.live}) =>
      ProviderScope(
        overrides: [
          friendsModeProvider.overrideWithValue(mode),
          cacheServiceProvider.overrideWithValue(cache),
          nudgesApiProvider.overrideWithValue(api),
          friendDiscoveryProvider.overrideWithValue(
            SampleFriendDiscovery(const [
              FriendCandidate(
                id: 'p1',
                name: 'Ruth Sample',
                reason: SuggestionReason.branch,
                branch: 'Kharis London',
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: Scaffold(body: child),
        ),
      );

  KSwitch muteSwitch(WidgetTester tester) => tester.widget<KSwitch>(
    find.descendant(
      of: find.byKey(const Key('friend-mute-nudges')),
      matching: find.byType(KSwitch),
    ),
  );

  group('muting a friend’s nudges', () {
    testWidgets('mutes and unmutes on the API, and says they aren’t told', (
      tester,
    ) async {
      await tester.pumpWidget(host(MuteNudgesRow(friend: _ade)));
      await tester.pumpAndSettle();
      expect(muteSwitch(tester).value, isFalse);
      expect(find.textContaining("They won't be told"), findsOneWidget);

      await tester.tap(find.byType(KSwitch));
      await tester.pumpAndSettle();
      expect(api.calls, ['mute f-ade']);
      expect(muteSwitch(tester).value, isTrue);
      expect(find.textContaining("They aren't told"), findsOneWidget);

      await tester.tap(find.byType(KSwitch));
      await tester.pumpAndSettle();
      expect(api.calls, ['mute f-ade', 'unmute f-ade']);
      expect(muteSwitch(tester).value, isFalse);
    });

    testWidgets('a friend muted before shows as muted', (tester) async {
      await tester.pumpWidget(
        host(
          MuteNudgesRow(
            friend: Friend(
              id: 'f-esther',
              name: 'Esther Asante',
              status: FriendStatus.friend,
              since: DateTime(2026),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(muteSwitch(tester).value, isTrue);
    });

    testWidgets('a refusal puts the switch back', (tester) async {
      api.fail = true;
      await tester.pumpWidget(host(MuteNudgesRow(friend: _ade)));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KSwitch));
      await tester.pumpAndSettle();
      expect(muteSwitch(tester).value, isFalse);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('sample friends are muted on this phone only', (tester) async {
      await tester.pumpWidget(
        host(MuteNudgesRow(friend: _ade), mode: FriendsMode.sample),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KSwitch));
      await tester.pumpAndSettle();
      expect(api.calls, isEmpty);
      expect(muteSwitch(tester).value, isTrue);
      expect(cache.getPreference<Object?>('nudge_mutes_sample', null), [
        'f-ade',
      ]);
    });
  });

  group('Finding friends after creating an account', () {
    testWidgets('shows who can find them, then Suggested for you', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const FriendsPrivacyScreen(setup: true), mode: FriendsMode.sample),
      );
      await tester.pumpAndSettle();
      expect(find.text('Everyone'), findsOneWidget);
      expect(find.byKey(const Key('suggested-for-you')), findsOneWidget);
      expect(find.text('Ruth Sample'), findsOneWidget);
      expect(find.text('See all'), findsNothing);
      // Continue comes after the suggestions.
      await tester.scrollUntilVisible(
        find.byKey(const Key('friends-privacy-continue')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('friends-privacy-continue')), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('Friends privacy from Settings has no suggestions', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const FriendsPrivacyScreen(), mode: FriendsMode.sample),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('suggested-for-you')), findsNothing);
    });
  });
}
