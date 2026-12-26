import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/shared/models/user.dart';

// ── Fakes ─────────────────────────────────────────────────────────────────────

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

Response<dynamic> _ok(Object? data, [int status = 200]) => Response<dynamic>(
  requestOptions: RequestOptions(),
  statusCode: status,
  data: data,
);

DioException _fail(int status, [String? message]) => DioException(
  requestOptions: RequestOptions(),
  type: DioExceptionType.badResponse,
  response: Response<dynamic>(
    requestOptions: RequestOptions(),
    statusCode: status,
    data: {'status': false, 'message': ?message, 'data': null},
  ),
);

/// Answers each endpoint with the handler set for it, and records calls.
class _FakeApi extends AuthApi {
  final calls = <String>[];
  final bodies = <String, Object?>{};

  Future<Response<dynamic>> Function()? onLogin;
  Future<Response<dynamic>> Function()? onRegister;
  Future<Response<dynamic>> Function()? onMe;
  Future<Response<dynamic>> Function()? onUpdateMe;
  Future<Response<dynamic>> Function()? onDeleteMe;
  Future<Response<dynamic>> Function()? onLogout;
  Future<Response<dynamic>> Function()? onForgot;

  Future<Response<dynamic>> _call(
    String name,
    Future<Response<dynamic>> Function()? handler, [
    Object? body,
  ]) {
    calls.add(name);
    bodies[name] = body;
    return handler?.call() ?? Future.value(_ok({'status': true}));
  }

  @override
  Future<Response> login({required String email, required String password}) =>
      _call('login', onLogin, {'email': email, 'password': password});

  @override
  Future<Response> register(Map<String, dynamic> body) =>
      _call('register', onRegister, body);

  @override
  Future<Response> me() => _call('me', onMe);

  @override
  Future<Response> updateMe(Map<String, dynamic> body) =>
      _call('updateMe', onUpdateMe, body);

  @override
  Future<Response> deleteMe() => _call('deleteMe', onDeleteMe);

  @override
  Future<Response> logout() => _call('logout', onLogout);

  @override
  Future<Response> forgotPassword(String email) =>
      _call('forgotPassword', onForgot, email);

  @override
  Future<Response> addDevice({
    required String deviceToken,
    required String platform,
  }) => _call('addDevice', null, deviceToken);

  @override
  Future<Response> removeDevice({String? deviceToken}) =>
      _call('removeDevice', null, deviceToken);
}

Map<String, dynamic> _session({
  String token = 'tok-1',
  String displayName = 'Grace',
}) => {
  'status': true,
  'message': 'ok',
  'data': {
    'token': token,
    'user': {
      'id': 'u-1',
      'email': 'grace@kharis.org',
      'displayName': displayName,
      'role': 'user',
      'createdAt': '2025-01-02T00:00:00.000Z',
    },
  },
};

void main() {
  late _FakeApi api;
  late _MemoryStore store;
  late ApiAuthRepository repo;

  setUp(() {
    api = _FakeApi();
    store = _MemoryStore();
    repo = ApiAuthRepository(api: api, store: store);
  });

  group('login', () {
    test('keeps the token and profile, and emits the member', () async {
      api.onLogin = () async => _ok(_session());
      final emitted = <User?>[];
      final sub = repo.authStateChanges.listen(emitted.add);
      await pumpEventQueue();

      final user = await repo.login(' grace@kharis.org ', 'secret');
      await pumpEventQueue();

      expect(user.id, 'u-1');
      expect(user.displayName, 'Grace');
      expect(store.token, 'tok-1');
      expect(store.user?['email'], 'grace@kharis.org');
      expect(api.bodies['login'], {
        'email': 'grace@kharis.org',
        'password': 'secret',
      });
      expect(emitted.last?.id, 'u-1');
      expect(repo.isAuthenticated, isTrue);
      expect(repo.usesPasswordSignIn, isTrue);
      await sub.cancel();
    });

    test('a 401 is InvalidCredentialsException with the API message', () {
      api.onLogin = () => Future.error(_fail(401, 'Invalid credentials'));
      expect(
        repo.login('grace@kharis.org', 'wrong'),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'Invalid credentials',
          ),
        ),
      );
    });

    test('a response without a token fails', () {
      api.onLogin = () async => _ok({'status': true, 'data': {}});
      expect(
        repo.login('grace@kharis.org', 'secret'),
        throwsA(isA<AuthRequestException>()),
      );
    });
  });

  group('register', () {
    test('a 409 is EmailAlreadyInUseException', () {
      api.onRegister = () => Future.error(_fail(409));
      expect(
        repo.register(
          email: 'grace@kharis.org',
          password: 'secret',
          displayName: 'Grace',
          role: 'user',
        ),
        throwsA(isA<EmailAlreadyInUseException>()),
      );
    });

    test('never asks for admin', () async {
      api.onRegister = () async => _ok(_session(), 201);
      await repo.register(
        email: 'grace@kharis.org',
        password: 'secret',
        displayName: 'Grace',
        role: 'admin',
      );
      expect((api.bodies['register']! as Map)['role'], 'user');
    });

    test('signs in when the sign-up answer has no token', () async {
      api.onRegister = () async => _ok({'status': true, 'data': null}, 201);
      api.onLogin = () async => _ok(_session());
      final user = await repo.register(
        email: 'grace@kharis.org',
        password: 'secret',
        displayName: 'Grace',
        role: 'user',
      );
      expect(api.calls, ['register', 'login']);
      expect(user.id, 'u-1');
      expect(store.token, 'tok-1');
    });
  });

  group('restoring a saved session', () {
    test('emits the saved member, then the refreshed profile', () async {
      store
        ..token = 'tok-1'
        ..user = ApiAuthRepository.userFromApi(
          (_session()['data'] as Map)['user'] as Map<String, dynamic>,
        ).toJson();
      api.onMe = () async => _ok(_session(displayName: 'Grace Renamed'));

      final emitted = <String?>[];
      final sub = repo.authStateChanges.listen(
        (u) => emitted.add(u?.displayName),
      );
      await pumpEventQueue();

      expect(emitted, containsAllInOrder(['Grace', 'Grace Renamed']));
      await sub.cancel();
    });

    test('ends the session when the API rejects the token', () async {
      store
        ..token = 'expired'
        ..user = User(
          id: 'u-1',
          email: 'grace@kharis.org',
          displayName: 'Grace',
          role: 'user',
          createdAt: DateTime(2025),
        ).toJson();
      api.onMe = () => Future.error(_fail(401, 'Invalid or expired token'));

      final emitted = <User?>[];
      final sub = repo.authStateChanges.listen(emitted.add);
      await pumpEventQueue();

      expect(emitted.last, isNull);
      expect(store.token, isNull);
      expect(store.user, isNull);
      await sub.cancel();
    });

    test('a saved profile without a token is signed out', () async {
      store.user = User(
        id: 'u-1',
        email: 'grace@kharis.org',
        displayName: 'Grace',
        createdAt: DateTime(2025),
      ).toJson();
      final first = await repo.authStateChanges.first;
      expect(first, isNull);
      expect(api.calls, isEmpty);
    });
  });

  group('guest', () {
    test('stays on the device and makes no API call', () async {
      final guest = await repo.loginAsGuest();
      expect(guest.role, 'guest');
      expect(guest.id, ApiAuthRepository.guestId);
      expect(repo.usesPasswordSignIn, isFalse);
      expect(store.token, isNull);
      expect(api.calls, isEmpty);

      // A relaunch restores the guest.
      final relaunched = ApiAuthRepository(api: api, store: store);
      expect((await relaunched.authStateChanges.first)?.role, 'guest');
    });
  });

  group('logout', () {
    test('ends the local session even when the API call fails', () async {
      api.onLogin = () async => _ok(_session());
      api.onLogout = () => Future.error(_fail(500));
      await repo.login('grace@kharis.org', 'secret');

      await repo.logout();

      expect(api.calls, containsAll(['removeDevice', 'logout']));
      expect(repo.currentUser, isNull);
      expect(store.token, isNull);
      expect(store.user, isNull);
    });
  });

  group('updateProfile', () {
    test('sends every field and adopts the profile the API keeps', () async {
      api.onLogin = () async => _ok(_session());
      await repo.login('grace@kharis.org', 'secret');
      api.onUpdateMe = () async => _ok({
        'status': true,
        'data': {
          'id': 'u-1',
          'email': 'grace@kharis.org',
          'display_name': 'Grace O',
          'phone_number': '0700',
        },
      });

      final user = await repo.updateProfile(
        displayName: 'Grace O',
        phone: '0700',
        branch: 'London',
        dob: DateTime(1990, 5, 17),
      );

      expect(api.bodies['updateMe'], {
        'displayName': 'Grace O',
        'branch': 'London',
        'phone': '0700',
        'dob': '1990-05-17',
      });
      expect(user.displayName, 'Grace O');
      expect(user.phone, '0700');
      // The API did not keep the branch, so the profile has none.
      expect(user.branch, isNull);
    });

    test('a 401 ends the session', () async {
      api.onLogin = () async => _ok(_session());
      await repo.login('grace@kharis.org', 'secret');
      api.onUpdateMe = () => Future.error(_fail(401));

      await expectLater(
        repo.updateProfile(displayName: 'X'),
        throwsA(isA<InvalidCredentialsException>()),
      );
      expect(repo.currentUser, isNull);
    });
  });

  group('password reset', () {
    test('an unknown address completes quietly', () async {
      api.onForgot = () => Future.error(_fail(404, 'User not found'));
      await repo.sendPasswordResetEmail('nobody@kharis.org');
      expect(api.bodies['forgotPassword'], 'nobody@kharis.org');
    });
  });

  group('deleteAccount', () {
    test('deletes, then ends the session', () async {
      api.onLogin = () async => _ok(_session());
      await repo.login('grace@kharis.org', 'secret');

      await repo.deleteAccount();

      expect(api.calls.last, 'deleteMe');
      expect(repo.currentUser, isNull);
      expect(store.token, isNull);
    });

    test('a 401 asks for a fresh sign-in', () async {
      api.onLogin = () async => _ok(_session());
      await repo.login('grace@kharis.org', 'secret');
      api.onDeleteMe = () => Future.error(_fail(401));

      await expectLater(
        repo.deleteAccount(),
        throwsA(isA<RecentLoginRequiredException>()),
      );
      expect(repo.currentUser, isNotNull);
    });

    test('reauthenticate says when the password is wrong', () async {
      api.onLogin = () async => _ok(_session());
      await repo.login('grace@kharis.org', 'secret');
      api.onLogin = () => Future.error(_fail(401));

      await expectLater(
        repo.reauthenticate('wrong'),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'That password is not correct',
          ),
        ),
      );
    });
  });

  test('userFromApi reads snake_case and first/last names', () {
    final user = ApiAuthRepository.userFromApi({
      '_id': 42,
      'email': 'grace@kharis.org',
      'first_name': 'Grace',
      'last_name': 'Oyelaran',
      'created_at': '2024-03-04T00:00:00Z',
      'branch': {'name': 'London'},
    });
    expect(user.id, '42');
    expect(user.displayName, 'Grace Oyelaran');
    expect(user.role, 'member');
    expect(user.branch, 'London');
    expect(user.createdAt.year, 2024);
  });
}
