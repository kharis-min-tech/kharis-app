import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/shared/storage.dart';

import 'api_service.dart';
import 'auth_repository.dart';

/// Where the session lives between launches: the API token in secure
/// storage, the member's profile (or the guest marker) in
/// SharedPreferences. An interface so tests can keep it in memory.
abstract class AuthSessionStore {
  Future<String?> readToken();
  Future<void> writeToken(String token);
  Future<Map<String, dynamic>?> readUser();
  Future<void> writeUser(Map<String, dynamic> user);

  /// Forgets the token and the profile.
  Future<void> clear();
}

/// [AuthSessionStore] on the device: [UserTokenManager] (Keychain /
/// Keystore) for the token, SharedPreferences for the profile.
class DeviceAuthSessionStore implements AuthSessionStore {
  @override
  Future<String?> readToken() => UserTokenManager.getAccessToken();

  @override
  Future<void> writeToken(String token) =>
      UserTokenManager.insertAccessToken(token);

  @override
  Future<Map<String, dynamic>?> readUser() async {
    final prefs = await SharedPreferences.getInstance();
    // Older builds also kept the token and the password in plain
    // SharedPreferences. Neither is read any more; remove them.
    await prefs.remove(AppConstants.userPassword);
    await prefs.remove(AppConstants.userToken);
    final raw = prefs.getString(AppConstants.userObject);
    if (raw == null) return null;
    try {
      final decoded = json.decode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeUser(Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.userObject, json.encode(user));
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.remove(AppConstants.userObject),
      prefs.remove(AppConstants.userToken),
      prefs.remove(AppConstants.userPassword),
      prefs.remove(AppConstants.identifier),
      UserTokenManager.deleteAccessToken(),
    ]);
  }
}

/// [AuthRepository] on the Kharis API: email + password accounts with a
/// bearer token, and a guest session that never leaves the device.
///
/// The token is attached to authenticated calls by [HeaderInterceptor],
/// which reads it from [UserTokenManager]; [DeviceAuthSessionStore] writes
/// it there.
class ApiAuthRepository implements AuthRepository {
  /// [readDeviceToken] gives this device's push token, so sign-out can
  /// remove it from the account even after a restart.
  ApiAuthRepository({
    required this._api,
    required this._store,
    this._readDeviceToken,
  }) {
    _unregisterExpiry = SessionExpiry.register(_onSessionExpired);
  }

  final AuthApi _api;
  final AuthSessionStore _store;
  final Future<String?> Function()? _readDeviceToken;
  late final void Function() _unregisterExpiry;

  /// Fires when a signed-in request finds the session has ended (401): the
  /// app then goes to sign-in and says why.
  Stream<void> get sessionExpired => _expired.stream;
  final _expired = StreamController<void>.broadcast();

  /// Stops listening for session expiry. For tests and provider disposal.
  void dispose() => _unregisterExpiry();

  /// A signed-in request answered 401: the sign-in is no longer valid
  /// (expired, password changed, account deleted). Ends the session here;
  /// the device cannot be unregistered any more, the token is refused.
  void _onSessionExpired() {
    if (!_isMember) return;
    unawaited(_endSession());
    _expired.add(null);
  }

  /// The id every guest session carries. Guests have no account, so there
  /// is nothing to key on.
  static const String guestId = 'guest';

  final _changes = StreamController<User?>.broadcast();
  User? _cached;
  Future<void>? _restoring;
  bool _refreshed = false;

  @override
  User? get currentUser => _cached;

  @override
  bool get isAuthenticated => _cached != null;

  bool get _isMember => _cached != null && _cached!.role != 'guest';

  /// The saved session first (so launch works offline), then every change.
  /// A saved member session is refreshed from `GET users/me` in the
  /// background, and ended if the API no longer accepts its token.
  @override
  Stream<User?> get authStateChanges {
    late final StreamController<User?> out;
    StreamSubscription<User?>? sub;
    out = StreamController<User?>(
      onListen: () async {
        sub = _changes.stream.listen(out.add);
        await _restore();
        if (!out.isClosed) out.add(_cached);
        // After the saved profile is out, so the fresh one always follows it.
        if (!_refreshed) {
          _refreshed = true;
          unawaited(refresh());
        }
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  Future<void> _restore() => _restoring ??= () async {
    final saved = await _store.readUser();
    if (saved == null) return;
    final User user;
    try {
      user = User.fromJson(saved);
    } catch (_) {
      await _store.clear();
      return;
    }
    // `??=`: a sign-in that finished while this was reading wins.
    if (user.role == 'guest') {
      _cached ??= user;
      return;
    }
    if (await _store.readToken() == null) {
      if (_cached == null) await _store.clear();
      return;
    }
    _cached ??= user;
  }();

  /// Reloads the member's profile from the API. Ends the session when the
  /// token is rejected; any other failure keeps the saved profile.
  Future<void> refresh() async {
    if (!_isMember) return;
    try {
      final user = _profileFrom((await _api.me()).data);
      if (user != null) await _setUser(user);
    } catch (e) {
      // A 401 has already ended the session (SessionExpiryInterceptor);
      // anything else keeps the saved profile.
      debugPrint('[auth] profile refresh skipped: ${ApiError.statusOf(e)}');
    }
  }

  @override
  Future<User> login(String email, String password) async {
    final Response response;
    try {
      response = await _api.login(email: email.trim(), password: password);
    } catch (e) {
      throw _mapError(e);
    }
    return _startSession(response.data);
  }

  @override
  Future<User> register({
    required String email,
    required String password,
    required String displayName,
    String? firstName,
    String? lastName,
  }) async {
    String? clean(String? v) => v == null || v.trim().isEmpty ? null : v.trim();
    final Response response;
    try {
      // Never a role: the API decides it.
      response = await _api.register({
        'email': email.trim(),
        'password': password,
        'displayName': displayName.trim(),
        'firstName': ?clean(firstName),
        'lastName': ?clean(lastName),
      });
    } catch (e) {
      throw _mapError(e);
    }
    // Some deployments answer a sign-up without a token; sign in for one.
    if (_tokenFrom(response.data) == null) return login(email, password);
    return _startSession(response.data);
  }

  @override
  Future<User> loginAsGuest() async {
    if (_isMember) await _endSession();
    final user = User(
      id: guestId,
      email: '',
      displayName: 'Guest',
      role: 'guest',
      createdAt: DateTime.now(),
    );
    await _store.clear();
    await _setUser(user);
    return user;
  }

  /// Signs out. While the token is still valid, this device is removed
  /// from the account (`GET users/devices`, then `DELETE users/devices/{id}`)
  /// so it stops getting the member's pushes, then the API session ends.
  /// Both are best effort: the local session ends regardless, so a member
  /// offline can still sign out of this device.
  @override
  Future<void> logout() async {
    if (_isMember) {
      await _quietly(_removeThisDevice);
      await _quietly(_api.logout);
    }
    await _endSession();
  }

  Future<void> _removeThisDevice() async {
    final token = _deviceToken ?? await _readDeviceToken?.call();
    if (token == null || token.isEmpty) return;
    final id = deviceIdFor(token, (await _api.devices()).data);
    if (id != null) await _api.removeDevice(id);
  }

  /// The id of the device registered with push [token] in a
  /// `GET users/devices` answer, matched on `device_token`.
  @visibleForTesting
  static String? deviceIdFor(String token, Object? body) {
    final payload = body is Map ? body['data'] : body;
    final list = payload is List
        ? payload
        : payload is Map && payload['devices'] is List
        ? payload['devices'] as List
        : const [];
    for (final device in list) {
      if (device is! Map) continue;
      final value = device['device_token'] ?? device['deviceToken'];
      final id = device['id'];
      if (value == token && id != null) return '$id';
    }
    return null;
  }

  /// Asks the API to email an 8-digit reset code. The API answers the same
  /// whether or not the email has an account, so the screen always says
  /// "If this email has an account, we've sent a code."
  @override
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _api.forgotPassword(email.trim());
    } catch (e) {
      throw _mapError(e);
    }
  }

  /// Sets a new password with the emailed [code] (kept as text: it can
  /// start with 0). Every device is signed out by the API; this one too.
  Future<void> resetPassword({
    required String email,
    required String code,
    required String password,
  }) async {
    try {
      await _api.resetPassword(
        email: email.trim(),
        code: code.trim(),
        password: password,
      );
    } catch (e) {
      throw _mapError(e);
    }
    if (_isMember) await _endSession();
  }

  /// Confirms the email with the 6-digit [code] from the sign-up email.
  Future<void> verifyEmail(String code) async {
    try {
      await _api.verifyEmail(code.trim());
    } catch (e) {
      if (ApiError.statusOf(e) == 429) {
        throw const AuthRequestException(
          'Too many wrong codes. Ask for a new code and try again.',
        );
      }
      throw _mapError(e);
    }
    await _markVerified();
  }

  /// Emails a new verification code; the previous one stops working.
  /// An already verified email counts as success.
  Future<void> resendVerification() async {
    try {
      await _api.resendVerification();
    } catch (e) {
      switch (ApiError.statusOf(e)) {
        case 409:
          await _markVerified();
          throw const EmailAlreadyVerifiedException();
        case 503:
          throw const AuthRequestException(
            "We can't send emails yet. Tap Skip for now and verify later.",
          );
      }
      throw _mapError(e);
    }
  }

  Future<void> _markVerified() async {
    final user = _cached;
    if (user != null && _isMember) {
      await _setUser(user.copyWith(isEmailVerified: true));
    }
  }

  @override
  bool get usesPasswordSignIn => _isMember;

  /// Deletes the account with `DELETE users/me {password}`, which checks
  /// the password itself, then ends the session. 403 means a wrong
  /// password; the session stays.
  @override
  Future<void> deleteAccount({String? password}) async {
    if (!_isMember) return;
    if (password == null || password.isEmpty) {
      throw const RecentLoginRequiredException();
    }
    try {
      await _api.deleteMe(password: password);
    } catch (e) {
      if (ApiError.statusOf(e) == 403) {
        throw InvalidCredentialsException(
          _messageOfError(e) ?? 'That password is not correct.',
        );
      }
      throw _mapError(e);
    }
    await _endSession();
  }

  /// Sends the given profile fields to `PATCH users/me` and adopts the
  /// profile the API answers with (or, if it answers without one,
  /// `GET users/me`). Null fields are left out; pass `''` to clear one.
  /// [branch] is the branch's Kharis API id (`Branch.apiId`), not its name;
  /// `setActiveBranch` is the one caller that sets it.
  ///
  /// The API documents only `displayName`, `firstName` and `lastName`; the
  /// other fields are sent too and saved only if the API accepts them. The
  /// returned profile is what the API kept, so compare it with what was sent
  /// to tell whether a field stuck.
  Future<User> updateProfile({
    String? displayName,
    String? firstName,
    String? lastName,
    String? branch,
    String? photoUrl,
    String? phone,
    DateTime? dob,
  }) async {
    if (!_isMember) {
      throw const InvalidCredentialsException('Not signed in');
    }
    final body = <String, dynamic>{
      'displayName': ?displayName,
      'firstName': ?firstName,
      'lastName': ?lastName,
      'branchId': ?branch,
      // The API stores the profile photo's URL as imageUrl.
      'imageUrl': ?photoUrl,
      'phone': ?phone,
      // YYYY-MM-DD, as the API takes it.
      if (dob != null) 'dob': dob.toIso8601String().substring(0, 10),
    };
    if (body.isEmpty) return _cached!;
    try {
      final response = await _api.updateMe(body);
      if (kDebugMode) {
        // Field names only: values are personal details.
        debugPrint('[auth] PATCH users/me ${body.keys.toList()}');
      }
      final user =
          _profileFrom(response.data) ?? _profileFrom((await _api.me()).data);
      if (user != null) await _setUser(user);
      return _cached!;
    } catch (e) {
      throw _mapError(e);
    }
  }

  String? _deviceToken;

  /// Registers this device's push token with the member's account, so the
  /// API can send them direct pushes. No-op for guests, signed-out sessions
  /// and platforms the API does not take (web, desktop). Never throws.
  Future<void> registerDevice(String token) async {
    _deviceToken = token;
    if (!_isMember || kIsWeb) return;
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => null,
    };
    if (platform == null) return;
    await _quietly(
      () => _api.addDevice(deviceToken: token, platform: platform),
    );
  }

  // ── Session ────────────────────────────────────────────────────────────────

  Future<User> _startSession(Object? body) async {
    final token = _tokenFrom(body);
    final user = _userFrom(body);
    if (token == null || user == null) {
      throw AuthRequestException(
        _messageFrom(body) ?? 'Sign-in failed. Please try again.',
      );
    }
    await _store.writeToken(token);
    await _setUser(user);
    return user;
  }

  Future<void> _setUser(User user) async {
    _cached = user;
    await _store.writeUser(user.toJson());
    _changes.add(user);
  }

  Future<void> _endSession() async {
    _cached = null;
    await _store.clear();
    _changes.add(null);
  }

  static Future<void> _quietly(Future<Object?> Function() call) async {
    try {
      await call();
    } catch (e) {
      debugPrint('[auth] best-effort call failed: ${ApiError.statusOf(e)}');
    }
  }

  // ── Parsing ────────────────────────────────────────────────────────────────

  /// The API wraps payloads as `{status, message, data}`; tolerate a bare
  /// payload too.
  static Map<String, dynamic>? _payload(Object? body) {
    if (body is! Map) return null;
    final data = body['data'];
    return Map<String, dynamic>.from(data is Map ? data : body);
  }

  static String? _tokenFrom(Object? body) {
    final payload = _payload(body);
    for (final key in const ['token', 'accessToken', 'access_token']) {
      final value = payload?[key] ?? (body is Map ? body[key] : null);
      if (value is String && value.isNotEmpty) return value;
    }
    return null;
  }

  static User? _userFrom(Object? body) {
    final payload = _payload(body);
    if (payload == null) return null;
    final user = payload['user'];
    if (user is Map) return userFromApi(Map<String, dynamic>.from(user));
    return payload.containsKey('email') ? userFromApi(payload) : null;
  }

  /// The member from a /users/me reply. That reply has no role, so the
  /// role login or register gave is kept rather than replaced by a default.
  User? _profileFrom(Object? body) {
    final user = _userFrom(body);
    if (user == null) return null;
    final payload = _payload(body);
    final source = payload?['user'] is Map ? payload!['user'] as Map : payload;
    final hasRole = source?['role'] is String;
    return hasRole || _cached?.role == null
        ? user
        : user.copyWith(role: _cached!.role);
  }

  static String? _messageFrom(Object? body) => ApiError.messageOf(body);

  static String? _messageOfError(Object error) =>
      error is DioException ? _messageFrom(error.response?.data) : null;

  /// A [User] from the API's user object. Accepts camelCase and snake_case
  /// keys, since the API's user shape is not published.
  @visibleForTesting
  static User userFromApi(Map<String, dynamic> json) {
    String? text(List<String> keys) {
      for (final key in keys) {
        final value = json[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
        if (value is num) return value.toString();
        if (value is Map && value['name'] is String) {
          return (value['name'] as String).trim();
        }
      }
      return null;
    }

    final first = text(['firstName', 'first_name']);
    final last = text(['lastName', 'last_name']);
    final fullName = [?first, ?last].join(' ');
    return User(
      id: text(['id', '_id', 'uid', 'userId', 'user_id']) ?? '',
      email: text(['email']) ?? '',
      displayName:
          text(['displayName', 'display_name', 'name']) ??
          (fullName.isEmpty ? 'Member' : fullName),
      firstName: first,
      lastName: last,
      role: text(['role']) ?? 'member',
      branch: _branchFrom(json),
      photoUrl: text([
        'imageUrl',
        'image_url',
        'profileImage',
        'profile_image',
        'photoUrl',
        'photo_url',
        'avatarUrl',
        'avatar_url',
      ]),
      phone: text(['phone', 'phoneNumber', 'phone_number']),
      dob: DateTime.tryParse(
        text(['dob', 'dateOfBirth', 'date_of_birth']) ?? '',
      ),
      isEmailVerified: switch (json['isEmailVerified'] ??
          json['is_email_verified'] ??
          json['emailVerified']) {
        final bool b => b,
        final num n => n != 0,
        _ => null,
      },
      createdAt:
          DateTime.tryParse(text(['createdAt', 'created_at']) ?? '') ??
          DateTime.now(),
    );
  }

  /// The member's branch from the API's user object: preferably its id
  /// (`branchId`, `branch_id`, a `branch` UUID, or the `id` of a `branch`
  /// object), else a slug or name the app can still match to a branch.
  static String? _branchFrom(Map<String, dynamic> json) {
    String? clean(Object? v) {
      if (v is num) return v.toString();
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty ? null : t;
    }

    final id = clean(json['branchId']) ?? clean(json['branch_id']);
    if (id != null) return id;
    final branch = json['branch'];
    if (branch is Map) {
      return clean(branch['id']) ??
          clean(branch['slug']) ??
          clean(branch['name']);
    }
    return clean(branch) ??
        clean(json['branchSlug']) ??
        clean(json['branch_slug']) ??
        clean(json['branchName']) ??
        clean(json['branch_name']);
  }

  /// Turns an API failure into one of the [AuthRepository] exceptions, whose
  /// messages are safe to show. The wording rules live in [ApiError].
  ///
  /// A 401 here is from sign-in or sign-up (wrong details, or an email that
  /// already has an account) or from a signed-in request, whose session the
  /// interceptor has already ended; either way the message is shown.
  static Object _mapError(Object error) {
    if (error is! DioException) {
      return error is Exception ? error : AuthRequestException('$error');
    }
    final message = _messageFrom(error.response?.data);
    switch (error.response?.statusCode) {
      case 401:
        return InvalidCredentialsException(
          message ?? 'Invalid email or password',
        );
      case 403:
        return InvalidCredentialsException(
          message ?? 'You are not allowed to do that.',
        );
      case 409:
        return EmailAlreadyInUseException(
          message ?? 'An account with this email already exists',
        );
      case 400:
      case 422:
        return InvalidCredentialsException(
          message ?? 'Check your details and try again',
        );
      case 429:
        return const AuthRequestException(ApiError.tooManyAttempts);
    }
    return AuthRequestException(ApiError.describe(error));
  }
}
