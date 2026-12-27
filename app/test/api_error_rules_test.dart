import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/shared/network/network_request.dart';

/// Answers every request with the status and body routed for its path, and
/// records what was sent.
class _FakeNetwork implements HttpClientAdapter {
  final routes = <String, (int, Object?)>{};
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = routes[options.uri.path] ?? (200, {"status": true});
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
}

class _MemoryStore implements AuthSessionStore {
  String? token;
  Map<String, dynamic>? user;

  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> writeToken(String token) async => this.token = token;
  @override
  Future<Map<String, dynamic>?> readUser() async => user;
  @override
  Future<void> writeUser(Map<String, dynamic> user) async => this.user = user;
  @override
  Future<void> clear() async {
    token = null;
    user = null;
  }
}

Map<String, Object?> _fail(String message) => {
  'status': false,
  'message': message,
  'data': null,
};

void main() {
  late _FakeNetwork network;
  late _MemoryStore store;
  late ApiAuthRepository repo;

  setUp(() async {
    // The token the signed-in client attaches (UserTokenManager).
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.userToken: 'tok-1',
    });
    network = _FakeNetwork();
    store = _MemoryStore();
    repo = ApiAuthRepository(
      api: AuthApi(
        http: HttpService(baseUrl: AppURL.baseUrl, adapter: network),
        authorizedHttp: HttpService(
          baseUrl: AppURL.baseUrl,
          hasAuthorization: true,
          adapter: network,
        ),
      ),
      store: store,
    );
    // Signed in as a member.
    store
      ..token = 'tok-1'
      ..user = User(
        id: 'u-1',
        email: 'grace@kharis.org',
        displayName: 'Grace',
        role: 'user',
        createdAt: DateTime(2025),
      ).toJson();
    await repo.authStateChanges.first;
  });
  tearDown(() => repo.dispose());

  group('ApiError', () {
    DioException failure(int status, Object? body) => DioException(
      requestOptions: RequestOptions(),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(),
        statusCode: status,
        data: body,
      ),
    );

    test('shows the API message, or its error field', () {
      expect(ApiError.describe(failure(400, _fail('Bad code'))), 'Bad code');
      expect(
        ApiError.describe(failure(403, {'error': 'Not allowed'})),
        'Not allowed',
      );
    });

    test('429 always asks to wait a minute', () {
      expect(
        ApiError.describe(failure(429, _fail('Too many'))),
        ApiError.tooManyAttempts,
      );
    });

    test('offline reads as offline', () {
      expect(
        ApiError.describe(
          DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.connectionError,
          ),
        ),
        ApiError.offline,
      );
    });

    test('only 401 is session expiry', () {
      expect(ApiError.isSessionExpiry(failure(401, null)), isTrue);
      expect(ApiError.isSessionExpiry(failure(403, null)), isFalse);
      expect(ApiError.isSessionExpiry(failure(429, null)), isFalse);
    });
  });

  group('signed-in requests', () {
    test('a 401 clears the token and reports the expired session', () async {
      network.routes['/api/users/me'] = (
        401,
        _fail('Invalid or expired token'),
      );
      final expired = expectLater(repo.sessionExpired, emits(null));

      await expectLater(
        repo.updateProfile(displayName: 'X'),
        throwsA(isA<InvalidCredentialsException>()),
      );
      await expired;
      await pumpEventQueue();

      expect(repo.currentUser, isNull);
      expect(store.token, isNull);
      expect(store.user, isNull);
    });

    test('a 403 shows the message and keeps the session', () async {
      network.routes['/api/users/me'] = (403, _fail('You cannot do that'));
      var expired = false;
      final sub = repo.sessionExpired.listen((_) => expired = true);

      await expectLater(
        repo.updateProfile(displayName: 'X'),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'You cannot do that',
          ),
        ),
      );
      await pumpEventQueue();
      expect(expired, isFalse);
      expect(store.token, 'tok-1');
      await sub.cancel();
    });

    test('a 429 asks to wait a minute and keeps the session', () async {
      network.routes['/api/users/me'] = (429, _fail('Slow down'));
      await expectLater(
        repo.updateProfile(displayName: 'X'),
        throwsA(
          isA<AuthRequestException>().having(
            (e) => e.message,
            'message',
            ApiError.tooManyAttempts,
          ),
        ),
      );
      expect(store.token, 'tok-1');
    });

    test('a 403 on delete is a wrong password, not a sign-out', () async {
      network.routes['/api/users/me'] = (403, _fail('Incorrect password'));
      await expectLater(
        repo.deleteAccount(password: 'wrong'),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'Incorrect password',
          ),
        ),
      );
      expect(repo.currentUser, isNotNull);
      final sent = network.requests.singleWhere((r) => r.method == 'DELETE');
      expect(sent.data, {'password': 'wrong'});
    });
  });

  group('sign-in and sign-up', () {
    test('a 401 from login shows the message and is not a sign-out', () async {
      network.routes['/api/auth/login'] = (401, _fail('Invalid credentials'));
      var expired = false;
      final sub = repo.sessionExpired.listen((_) => expired = true);

      await expectLater(
        repo.login('grace@kharis.org', 'wrong'),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'Invalid credentials',
          ),
        ),
      );
      await pumpEventQueue();
      expect(expired, isFalse);
      // The member already signed in is untouched.
      expect(store.token, 'tok-1');
      await sub.cancel();
    });

    test(
      'a 401 from register shows the message and is not a sign-out',
      () async {
        network.routes['/api/auth/register'] = (
          401,
          _fail('An account with this email already exists'),
        );
        await expectLater(
          repo.register(
            email: 'grace@kharis.org',
            password: 'secret12',
            displayName: 'Grace',
          ),
          throwsA(
            isA<InvalidCredentialsException>().having(
              (e) => e.message,
              'message',
              'An account with this email already exists',
            ),
          ),
        );
        expect(store.token, 'tok-1');
      },
    );

    test('signed-in requests send the token; login does not', () async {
      network.routes['/api/auth/login'] = (401, _fail('Invalid credentials'));
      await expectLater(
        repo.login('grace@kharis.org', 'wrong'),
        throwsA(isA<InvalidCredentialsException>()),
      );
      final login = network.requests.singleWhere(
        (r) => r.uri.path == '/api/auth/login',
      );
      expect(login.headers['Authorization'], isNull);
      final me = network.requests.firstWhere(
        (r) => r.uri.path == '/api/users/me',
      );
      expect(me.headers['Authorization'], 'Bearer tok-1');
    });
  });
}
