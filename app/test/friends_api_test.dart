import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/features/friends/data/api_friends_repository.dart';
import 'package:kharis_app/features/friends/data/device_contacts.dart';
import 'package:kharis_app/features/friends/data/friend_discovery.dart';
import 'package:kharis_app/features/friends/data/friend_models.dart';
import 'package:kharis_app/features/friends/data/friends_api.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/friends/providers/friends_sync.dart';
import 'package:kharis_app/shared/network/network_request.dart';

import 'support/fake_cache_service.dart';

/// Answers each request with the status and body routed for its method and
/// path, and records what was sent.
class _Network implements HttpClientAdapter {
  final routes = <String, (int, Object?)>{};
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final key = '${options.method} ${options.uri.path}';
    final (status, body) = routes[key] ?? (200, {'status': true, 'data': null});
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  List<String> get sent => [
    for (final r in requests) '${r.method} ${r.uri.path}',
  ];
}

Map<String, Object?> _ok(Object? data) => {
  'status': true,
  'message': 'ok',
  'data': data,
};

const _grace = {
  'id': 'u-grace',
  'name': 'Grace Mensah',
  'firstName': 'Grace',
  'imageUrl': 'https://images.kharis.org/profile-images/g.png',
  'branch': 'Kharis London',
  'status': 'friend',
  'since': '2026-12-01T10:00:00.000Z',
  'planIds': ['john-21'],
};
const _david = {
  'id': 'u-david',
  'name': 'David Owusu',
  'branch': 'Kharis Chatham',
  'status': 'incoming',
  'since': '2026-12-27T10:00:00.000Z',
  'planIds': <String>[],
};

void main() {
  late _Network network;
  late FriendsApi api;
  late FakeCacheService cache;

  setUp(() {
    // The token the signed-in client attaches (UserTokenManager).
    FlutterSecureStorage.setMockInitialValues({AppConstants.userToken: 'tok'});
    network = _Network();
    api = FriendsApi(
      http: HttpService(
        baseUrl: AppURL.baseUrl,
        hasAuthorization: true,
        adapter: network,
      ),
    );
    cache = FakeCacheService();
    network.routes['GET /api/friends'] = (
      200,
      _ok({
        'code': 'KH-7GQ2MX',
        'people': [_grace, _david],
      }),
    );
    network.routes['GET /api/friends/shares'] = (
      200,
      _ok([
        {
          'id': 's1',
          'friendId': 'u-grace',
          'fromMe': false,
          'kind': 'verse',
          'sentAt': '2026-12-27T08:00:00.000Z',
          'target': 'JHN.3.16',
          'title': 'John 3:16',
          'body': null,
          'note': null,
          'liked': false,
          'seen': false,
        },
      ]),
    );
    network.routes['GET /api/friends/activity'] = (
      200,
      _ok([
        {
          'friendId': 'u-grace',
          'kind': 'readDay',
          'planId': 'john-21',
          'at': '2026-12-27T07:00:00.000Z',
          'day': 4,
        },
      ]),
    );
  });

  group('ApiFriendsRepository', () {
    test('refresh reads friends, requests, shares and activity', () async {
      final repo = ApiFriendsRepository(api, cache, memberId: 'me');
      await repo.refresh();

      expect(repo.myCode, 'KH-7GQ2MX');
      final grace = repo.people.firstWhere((p) => p.id == 'u-grace');
      expect(grace.status, FriendStatus.friend);
      expect(grace.campus, 'Kharis London');
      expect(grace.imageUrl, endsWith('g.png'));
      expect(grace.planIds, {'john-21'});
      expect(
        repo.people.firstWhere((p) => p.id == 'u-david').status,
        FriendStatus.incoming,
      );
      expect(repo.shares.single.target, 'JHN.3.16');
      expect(repo.activity.single.day, 4);
    });

    test('the last answer is kept, so Friends opens offline', () async {
      await ApiFriendsRepository(api, cache, memberId: 'me').refresh();
      network.routes['GET /api/friends'] = (500, {'error': 'down'});

      final offline = ApiFriendsRepository(api, cache, memberId: 'me');
      expect(offline.people.map((p) => p.id), contains('u-grace'));
      await offline.refresh();
      expect(offline.people, hasLength(2), reason: 'a failure keeps them');

      final someoneElse = ApiFriendsRepository(api, cache, memberId: 'other');
      expect(someoneElse.people, isEmpty, reason: 'each member their own');
    });

    test('accepting shows at once, and is undone when refused', () async {
      final repo = ApiFriendsRepository(api, cache, memberId: 'me');
      await repo.refresh();
      network.routes['POST /api/friends/u-david/accept'] = (
        500,
        {'error': 'x'},
      );
      await expectLater(repo.accept('u-david'), throwsA(isA<DioException>()));
      expect(
        repo.people.firstWhere((p) => p.id == 'u-david').status,
        FriendStatus.incoming,
      );

      network.routes['POST /api/friends/u-david/accept'] = (200, _ok(null));
      await repo.accept('u-david');
      expect(
        repo.people.firstWhere((p) => p.id == 'u-david').status,
        FriendStatus.friend,
      );
    });

    test('a request already answered elsewhere is not an error', () async {
      final repo = ApiFriendsRepository(api, cache, memberId: 'me');
      await repo.refresh();
      network.routes['POST /api/friends/u-david/decline'] = (
        404,
        {
          'status': false,
          'message': 'That friend request is no longer waiting',
        },
      );
      await repo.decline('u-david');
      await pumpEventQueue();
      final after = network.sent.skip(
        network.sent.indexOf('POST /api/friends/u-david/decline'),
      );
      expect(after, contains('GET /api/friends'), reason: 'reloads instead');
    });

    test('requests by code or by member read the result', () async {
      final repo = ApiFriendsRepository(api, cache, memberId: 'me');
      await repo.refresh();
      network.routes['POST /api/friends/requests'] = (
        200,
        _ok({'result': 'accepted', 'person': null}),
      );
      expect(await repo.requestUser('u-x'), AddFriendResult.accepted);
      expect(
        network.requests
            .lastWhere((r) => r.uri.path == '/api/friends/requests')
            .data,
        {'userId': 'u-x'},
      );

      network.routes['POST /api/friends/requests'] = (
        200,
        _ok({'result': 'sent'}),
      );
      expect(await repo.sendRequest(' kh-abc 123'), AddFriendResult.sent);
      expect(
        network.requests
            .lastWhere((r) => r.uri.path == '/api/friends/requests')
            .data,
        {'code': 'KH-ABC123'},
      );
      expect(await repo.sendRequest('KH-7GQ2MX'), AddFriendResult.self);
    });

    test('shares go only to friends', () async {
      final repo = ApiFriendsRepository(api, cache, memberId: 'me');
      await repo.refresh();
      await repo.share(
        {'u-grace', 'u-david'},
        const ShareDraft.verse(
          usfm: 'PHP.4.13',
          reference: 'Philippians 4:13',
          text: 'I can do all things through Christ',
          version: 'KJV',
        ),
      );
      final sent = network.requests.firstWhere(
        (r) => r.method == 'POST' && r.uri.path == '/api/friends/shares',
      );
      expect((sent.data as Map)['friendIds'], ['u-grace']);
      expect((sent.data as Map)['kind'], 'verse');
    });
  });

  group('discovery', () {
    test('suggestions and search pages come with their cursor', () async {
      network.routes['GET /api/friends/suggestions'] = (
        200,
        _ok({
          'items': [
            {
              'id': 'u-ruth',
              'name': 'Ruth Boateng',
              'branch': 'Kharis London',
              'reason': 'mutual',
              'mutualCount': 3,
              'mutualNames': ['Ade', 'Esther'],
            },
            {'id': 'u-new', 'name': 'Sam K', 'reason': 'new'},
          ],
          'nextCursor': 'abc',
        }),
      );
      final page = await ApiFriendDiscovery(api).suggestions(cursor: 'prev');
      expect(page.nextCursor, 'abc');
      expect(page.items.first.reason, SuggestionReason.mutual);
      expect(page.items.last.reason, SuggestionReason.newHere);
      expect(network.requests.last.uri.queryParameters, {'cursor': 'prev'});

      network.routes['GET /api/friends/search'] = (
        200,
        _ok({
          'items': [
            {'id': 'u-1', 'name': 'Grace M', 'relation': 'outgoing'},
          ],
          'nextCursor': null,
        }),
      );
      final found = await ApiFriendDiscovery(api).search('Gr');
      expect(found.items.single.relation, PersonRelation.outgoing);
      expect(found.nextCursor, isNull);
      expect(network.requests.last.uri.queryParameters, {'q': 'Gr'});
    });
  });

  group('reason under a suggestion', () {
    FriendCandidate c(
      SuggestionReason reason, {
      int mutual = 0,
      List<String> names = const [],
    }) => FriendCandidate(
      id: 'x',
      name: 'Ruth B',
      branch: 'Kharis London',
      reason: reason,
      mutualCount: mutual,
      mutualNames: names,
    );

    test('mutual friends on Kharis, never contacts in common', () {
      expect(
        c(SuggestionReason.mutual, mutual: 1, names: ['Ade']).reasonText,
        'Friends with Ade',
      );
      expect(
        c(
          SuggestionReason.mutual,
          mutual: 2,
          names: ['Ade', 'Esther'],
        ).reasonText,
        'Friends with Ade and Esther',
      );
      expect(
        c(
          SuggestionReason.mutual,
          mutual: 3,
          names: ['Ade', 'Esther', 'Grace'],
        ).reasonText,
        'Friends with Ade, Esther and Grace',
      );
      expect(
        c(
          SuggestionReason.mutual,
          mutual: 3,
          names: ['Ade', 'Esther'],
        ).reasonText,
        'Friends with Ade, Esther and 1 other',
      );
      // Past three, a number instead of names.
      expect(
        c(
          SuggestionReason.mutual,
          mutual: 4,
          names: ['Ade', 'Esther', 'Grace'],
        ).reasonText,
        '4 mutual friends',
      );
      expect(
        c(SuggestionReason.mutual, mutual: 3).reasonText,
        '3 mutual friends',
      );
      expect(c(SuggestionReason.contacts).reasonText, 'From your contacts');
      expect(c(SuggestionReason.newHere).reasonText, 'New at Kharis London');
      expect(c(SuggestionReason.branch).reasonText, 'Kharis London');
      expect(c(SuggestionReason.explore).reasonText, 'Kharis London');
    });
  });

  group('contacts', () {
    test('numbers become E.164 with the branch country for national ones', () {
      expect(toE164('+44 7700 900123', dialCode: '233'), '+447700900123');
      expect(toE164('0044 7700 900123', dialCode: null), '+447700900123');
      expect(toE164('07700 900123', dialCode: '44'), '+447700900123');
      expect(toE164('024 412 3456', dialCode: '233'), '+233244123456');
      expect(toE164('07700 900123', dialCode: null), isNull);
      expect(toE164('7700900123', dialCode: '44'), isNull, reason: 'guessing');
      expect(toE164('112', dialCode: '44'), isNull);
      expect(toE164('(020) 7946-0018', dialCode: '44'), '+442079460018');
    });

    test('country names and codes map to calling codes', () {
      expect(dialCodeFor('United Kingdom'), '44');
      expect(dialCodeFor('GH'), '233');
      expect(dialCodeFor(' nigeria '), '234');
      expect(dialCodeFor('Narnia'), isNull);
      expect(dialCodeFor(null), isNull);
    });
  });

  group('whether the friends backend is live', () {
    test('asked without the session token: 401 is live, 404 is not', () async {
      Future<bool> answer(int status, {bool fallback = false}) {
        network.routes['GET /api/friends'] = (status, {'error': 'x'});
        return probeFriendsBackend(
          HttpService(baseUrl: AppURL.baseUrl, adapter: network),
          fallback: fallback,
        );
      }

      expect(await answer(401), isTrue);
      expect(await answer(404), isFalse);
      expect(await answer(503, fallback: true), isTrue, reason: 'last answer');
      expect(await answer(503), isFalse);
      expect(
        network.requests.every((r) => r.headers['Authorization'] == null),
        isTrue,
      );
    });
  });

  group('plan progress', () {
    test('sends what changed, leaves what was left, never twice', () async {
      String? stored;
      final puts = <String>[];
      final deletes = <String>[];
      var plans = <String, ({DateTime started, Set<int> done})>{
        'john-21': (started: DateTime(2026, 12), done: {0, 1}),
      };
      final sync = PlanProgressSync(
        read: () => plans,
        load: () => stored,
        store: (v) => stored = v,
        put: (id, days, _) async {
          puts.add('$id $days');
          return null;
        },
        delete: (id) async {
          deletes.add(id);
          return null;
        },
      );

      await sync.run();
      await sync.run();
      expect(puts, ['john-21 [0, 1]']);

      plans = {
        'john-21': (started: DateTime(2026, 12), done: {0, 1, 2}),
        'psalms-30': (started: DateTime(2026, 12, 20), done: {}),
      };
      await sync.run();
      expect(puts.skip(1), ['john-21 [0, 1, 2]', 'psalms-30 []']);

      plans = {'psalms-30': plans['psalms-30']!};
      await sync.run();
      expect(deletes, ['john-21']);
    });

    test('a failure is tried again next time', () async {
      String? stored;
      var fail = true;
      final puts = <String>[];
      final sync = PlanProgressSync(
        read: () => {
          'john-21': (started: DateTime(2026, 12), done: {0}),
        },
        load: () => stored,
        store: (v) => stored = v,
        put: (id, days, _) async {
          if (fail) throw Exception('offline');
          puts.add(id);
          return null;
        },
        delete: (_) async => null,
      );
      await sync.run();
      fail = false;
      await sync.run();
      expect(puts, ['john-21']);
    });
  });

  test('sample discovery pages, searches and matches contacts', () async {
    final sample = SampleFriendDiscovery(const [
      FriendCandidate(id: 'a', name: 'Ruth Sample'),
      FriendCandidate(
        id: 'b',
        name: 'Lydia Sample',
        reason: SuggestionReason.contacts,
      ),
    ]);
    expect((await sample.search('ly')).items.single.id, 'b');
    expect((await sample.contactMatches()).single.id, 'b');
    await sample.dismiss('a');
    expect((await sample.suggestions()).items.map((c) => c.id), ['b']);
  });

  test('settings read and write the API names', () {
    final s = FriendsSettings.fromApi({
      'findability': 'no_one',
      'shareProgress': false,
    });
    expect(s.findability, Findability.noOne);
    expect(s.shareProgress, isFalse);
    expect(s.allowNudges, isTrue);
    expect(s.copyWith(findability: Findability.branch).toJson(), {
      'findability': 'branch',
      'shareProgress': false,
      'allowNudges': true,
    });
    expect(FriendsSettings.fromApi(null), const FriendsSettings());
    expect(FriendsApiData.of({'data': 1}), 1);
  });
}
