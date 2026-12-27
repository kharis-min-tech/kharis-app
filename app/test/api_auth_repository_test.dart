import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/network/api_error.dart';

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
/// A signed-in call failing with 401 reports session expiry, as the real
/// client's SessionExpiryInterceptor does; sign-in, sign-up and the
/// password reset calls never do.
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
  Future<Response<dynamic>> Function()? onReset;
  Future<Response<dynamic>> Function()? onVerify;
  Future<Response<dynamic>> Function()? onResend;
  Future<Response<dynamic>> Function()? onDevices;

  Future<Response<dynamic>> _call(
    String name,
    Future<Response<dynamic>> Function()? handler, [
    Object? body,
    bool signedIn = true,
  ]) async {
    calls.add(name);
    bodies[name] = body;
    try {
      return await (handler?.call() ?? Future.value(_ok({'status': true})));
    } catch (e) {
      if (signedIn && ApiError.isSessionExpiry(e)) SessionExpiry.report();
      rethrow;
    }
  }

  @override
  Future<Response> login({required String email, required String password}) =>
      _call('login', onLogin, {'email': email, 'password': password}, false);

  @override
  Future<Response> register(Map<String, dynamic> body) =>
      _call('register', onRegister, body, false);

  @override
  Future<Response> me() => _call('me', onMe);

  @override
  Future<Response> updateMe(Map<String, dynamic> body) =>
      _call('updateMe', onUpdateMe, body);

  @override
  Future<Response> deleteMe({String? password}) => _call(
    'deleteMe',
    onDeleteMe,
    password == null ? null : {'password': password},
  );

  @override
  Future<Response> logout() => _call('logout', onLogout);

  @override
  Future<Response> forgotPassword(String email) =>
      _call('forgotPassword', onForgot, email, false);

  @override
  Future<Response> resetPassword({
    required String email,
    required String code,
    required String password,
  }) => _call('resetPassword', onReset, {
    'email': email,
    'code': code,
    'password': password,
  }, false);

  @override
  Future<Response> verifyEmail(String code) =>
      _call('verifyEmail', onVerify, {'code': code});

  @override
  Future<Response> resendVerification() =>
      _call('resendVerification', onResend);

  @override
  Future<Response> addDevice({
    required String deviceToken,
    required String platform,
  }) => _call('addDevice', null, deviceToken);

  @override
  Future<Response> devices() => _call('devices', onDevices);

  @override
  Future<Response> removeDevice(String id) => _call('removeDevice', null, id);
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
    repo = ApiAuthRepository(
      api: api,
      store: store,
      readDeviceToken: () async => 'fcm-1',
    );
  });
  tearDown(() => repo.dispose());

  Future<void> signIn() async {
    api.onLogin = () async => _ok(_session());
    await repo.login('grace@kharis.org', 'secret');
    api.calls.clear();
  }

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
      api.onRegister = () => Future.error(_fail(409, 'User already exists'));
      expect(
        repo.register(
          email: 'grace@kharis.org',
          password: 'secret12',
          displayName: 'Grace',
        ),
        throwsA(isA<EmailAlreadyInUseException>()),
      );
    });

    test('a 401 shows the message and is not a sign-out', () async {
      await signIn();
      api.onRegister = () =>
          Future.error(_fail(401, 'That email already has an account'));
      await expectLater(
        repo.register(
          email: 'other@kharis.org',
          password: 'secret12',
          displayName: 'Other',
        ),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'That email already has an account',
          ),
        ),
      );
      // The member who was signed in stays signed in.
      expect(repo.currentUser?.id, 'u-1');
      expect(store.token, 'tok-1');
    });

    test('never sends a role; sends first and last name when given', () async {
      api.onRegister = () async => _ok(_session(), 201);
      await repo.register(
        email: ' grace@kharis.org ',
        password: 'secret12',
        displayName: ' Grace ',
        firstName: 'Grace',
        lastName: '  ',
      );
      expect(api.bodies['register'], {
        'email': 'grace@kharis.org',
        'password': 'secret12',
        'displayName': 'Grace',
        'firstName': 'Grace',
      });
    });

    test('keeps the token and reads isEmailVerified', () async {
      api.onRegister = () async => _ok({
        'status': true,
        'data': {
          'token': 'tok-new',
          'user': {
            'id': 'u-2',
            'email': 'new@kharis.org',
            'displayName': 'New',
            'isEmailVerified': false,
            'createdAt': '2026-12-01T00:00:00.000Z',
          },
        },
      }, 201);
      final user = await repo.register(
        email: 'new@kharis.org',
        password: 'secret12',
        displayName: 'New',
      );
      expect(store.token, 'tok-new');
      expect(user.isEmailVerified, isFalse);
      expect(user.needsEmailVerification, isTrue);
    });

    test('signs in when the sign-up answer has no token', () async {
      api.onRegister = () async => _ok({'status': true, 'data': null}, 201);
      api.onLogin = () async => _ok(_session());
      final user = await repo.register(
        email: 'grace@kharis.org',
        password: 'secret12',
        displayName: 'Grace',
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

    test('GET /users/me has no role: the saved role is kept', () async {
      store
        ..token = 'tok-1'
        ..user = User(
          id: 'u-1',
          email: 'grace@kharis.org',
          displayName: 'Grace',
          role: 'admin',
          createdAt: DateTime(2025),
        ).toJson();
      // The live reply: the profile fields, never a role.
      api.onMe = () async => _ok({
        'status': true,
        'data': {
          'id': 'u-1',
          'email': 'grace@kharis.org',
          'displayName': 'Grace Renamed',
          'imageUrl': '',
          'isEmailVerified': true,
        },
      });

      final emitted = <User?>[];
      final sub = repo.authStateChanges.listen(emitted.add);
      await pumpEventQueue();
      await sub.cancel();

      final user = emitted.last;
      expect(user?.displayName, 'Grace Renamed');
      expect(user?.role, 'admin');
      expect(user?.photoUrl, isNull);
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
    test('removes this device by its id before signing out', () async {
      await signIn();
      api.onDevices = () async => _ok({
        'status': true,
        'data': [
          {'id': 'd-other', 'device_token': 'fcm-other'},
          {'id': 'd-1', 'device_token': 'fcm-1'},
        ],
      });

      await repo.logout();

      expect(api.calls, ['devices', 'removeDevice', 'logout']);
      expect(api.bodies['removeDevice'], 'd-1');
      expect(store.token, isNull);
    });

    test('ends the local session even when the API calls fail', () async {
      await signIn();
      api.onDevices = () => Future.error(_fail(500));
      api.onLogout = () => Future.error(_fail(500));

      await repo.logout();

      expect(api.calls, ['devices', 'logout']);
      expect(repo.currentUser, isNull);
      expect(store.token, isNull);
      expect(store.user, isNull);
    });

    test('deviceIdFor matches device_token', () {
      final body = {
        'data': [
          {'id': 7, 'device_token': 'a'},
          {'id': 8, 'deviceToken': 'b'},
        ],
      };
      expect(ApiAuthRepository.deviceIdFor('a', body), '7');
      expect(ApiAuthRepository.deviceIdFor('b', body), '8');
      expect(ApiAuthRepository.deviceIdFor('c', body), isNull);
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
        photoUrl: 'https://images.kharis.org/profile-images/a.jpg',
        dob: DateTime(1990, 5, 17),
      );

      expect(api.bodies['updateMe'], {
        'displayName': 'Grace O',
        'branchId': 'London',
        'imageUrl': 'https://images.kharis.org/profile-images/a.jpg',
        'phone': '0700',
        'dob': '1990-05-17',
      });
      expect(user.displayName, 'Grace O');
      expect(user.phone, '0700');
      // The API did not keep the branch, so the profile has none.
      expect(user.branch, isNull);
    });

    test('a 401 ends the session and reports it', () async {
      await signIn();
      final expired = expectLater(repo.sessionExpired, emits(null));
      api.onUpdateMe = () =>
          Future.error(_fail(401, 'Invalid or expired token'));

      await expectLater(
        repo.updateProfile(displayName: 'X'),
        throwsA(isA<InvalidCredentialsException>()),
      );
      await expired;
      await pumpEventQueue();
      expect(repo.currentUser, isNull);
      expect(store.token, isNull);
    });

    test('a 403 shows the message and keeps the session', () async {
      await signIn();
      api.onUpdateMe = () => Future.error(_fail(403, 'Not allowed'));
      await expectLater(
        repo.updateProfile(displayName: 'X'),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'Not allowed',
          ),
        ),
      );
      expect(repo.currentUser, isNotNull);
      expect(store.token, 'tok-1');
    });

    test('a 429 asks the member to wait a minute', () async {
      await signIn();
      api.onUpdateMe = () => Future.error(_fail(429, 'Slow down'));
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
      expect(repo.currentUser, isNotNull);
    });
  });

  group('forgot password', () {
    test('asks for a code by email', () async {
      await repo.sendPasswordResetEmail(' grace@kharis.org ');
      expect(api.bodies['forgotPassword'], 'grace@kharis.org');
    });

    test('a 429 asks the member to wait a minute', () {
      api.onForgot = () => Future.error(_fail(429));
      expect(
        repo.sendPasswordResetEmail('grace@kharis.org'),
        throwsA(
          isA<AuthRequestException>().having(
            (e) => e.message,
            'message',
            ApiError.tooManyAttempts,
          ),
        ),
      );
    });

    test('resets with the code kept as text, leading zero and all', () async {
      await repo.resetPassword(
        email: ' grace@kharis.org ',
        code: '01234567',
        password: 'newpass12',
      );
      expect(api.bodies['resetPassword'], {
        'email': 'grace@kharis.org',
        'code': '01234567',
        'password': 'newpass12',
      });
    });

    test('a wrong code shows the API message', () {
      api.onReset = () => Future.error(_fail(400, 'Invalid or expired code'));
      expect(
        repo.resetPassword(
          email: 'grace@kharis.org',
          code: '00000000',
          password: 'newpass12',
        ),
        throwsA(
          isA<InvalidCredentialsException>().having(
            (e) => e.message,
            'message',
            'Invalid or expired code',
          ),
        ),
      );
    });

    test('a reset signs this device out too', () async {
      await signIn();
      await repo.resetPassword(
        email: 'grace@kharis.org',
        code: '12345678',
        password: 'newpass12',
      );
      expect(repo.currentUser, isNull);
      expect(store.token, isNull);
    });
  });

  group('verify email', () {
    test('a right code marks the profile verified', () async {
      await signIn();
      await repo.verifyEmail('123456');
      expect(api.bodies['verifyEmail'], {'code': '123456'});
      expect(repo.currentUser?.isEmailVerified, isTrue);
    });

    test('resend: 503 says emails are not live yet', () async {
      await signIn();
      api.onResend = () => Future.error(_fail(503));
      await expectLater(
        repo.resendVerification(),
        throwsA(
          isA<AuthRequestException>().having(
            (e) => e.message,
            'message',
            contains('Skip for now'),
          ),
        ),
      );
    });

    test('resend: already verified marks the profile verified', () async {
      await signIn();
      api.onResend = () => Future.error(_fail(409));
      await expectLater(
        repo.resendVerification(),
        throwsA(isA<EmailAlreadyVerifiedException>()),
      );
      expect(repo.currentUser?.isEmailVerified, isTrue);
    });
  });

  group('deleteAccount', () {
    test('sends the password with the delete, then ends the session', () async {
      await signIn();

      await repo.deleteAccount(password: 'secret');

      // The password is checked by the delete itself, not by a new login.
      expect(api.calls, ['deleteMe']);
      expect(api.bodies['deleteMe'], {'password': 'secret'});
      expect(repo.currentUser, isNull);
      expect(store.token, isNull);
    });

    test('a 403 is a wrong password and keeps the session', () async {
      await signIn();
      api.onDeleteMe = () => Future.error(_fail(403, 'Incorrect password'));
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
      expect(store.token, 'tok-1');
    });

    test('without a password, asks for one and sends nothing', () async {
      await signIn();
      await expectLater(
        repo.deleteAccount(),
        throwsA(isA<RecentLoginRequiredException>()),
      );
      expect(api.calls, isEmpty);
    });

    test('a 401 ends the session', () async {
      await signIn();
      api.onDeleteMe = () =>
          Future.error(_fail(401, 'Invalid or expired token'));
      await expectLater(
        repo.deleteAccount(password: 'secret'),
        throwsA(isA<InvalidCredentialsException>()),
      );
      await pumpEventQueue();
      expect(repo.currentUser, isNull);
    });
  });

  test('userFromApi reads the photo from imageUrl', () {
    final user = ApiAuthRepository.userFromApi({
      'id': 'u-1',
      'email': 'grace@kharis.org',
      'imageUrl': 'https://images.kharis.org/profile-images/a.jpg',
    });
    expect(user.photoUrl, 'https://images.kharis.org/profile-images/a.jpg');
  });

  group('userFromApi branch', () {
    const id = '6c14550b-34f2-4875-923f-04c4706108b3';
    User parse(Map<String, dynamic> extra) => ApiAuthRepository.userFromApi({
      'id': 'u-1',
      'email': 'grace@kharis.org',
      ...extra,
    });

    test('reads branch_id and branchId', () {
      expect(parse({'branch_id': id}).branch, id);
      expect(parse({'branchId': id}).branch, id);
    });

    test('prefers the id of a branch object', () {
      expect(
        parse({
          'branch': {'id': id, 'name': 'Kharis London', 'slug': 'london'},
        }).branch,
        id,
      );
    });

    test('an id field wins over a branch name', () {
      expect(parse({'branch': 'London', 'branchId': id}).branch, id);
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
