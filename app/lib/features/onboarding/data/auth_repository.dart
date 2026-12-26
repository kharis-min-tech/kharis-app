import 'package:kharis_app/shared/models/user.dart';

// ── Exceptions ──────────────────────────────────────────────────────────────

class InvalidCredentialsException implements Exception {
  const InvalidCredentialsException([
    this.message = 'Invalid email or password',
  ]);
  final String message;
  @override
  String toString() => message;
}

class EmailAlreadyInUseException implements Exception {
  const EmailAlreadyInUseException([this.message = 'Email already in use']);
  final String message;
  @override
  String toString() => message;
}

/// The auth backend refused a sensitive operation (account deletion) until
/// the member confirms their password. Ask for it and retry with it.
class RecentLoginRequiredException implements Exception {
  const RecentLoginRequiredException([
    this.message = 'Please confirm your password to continue',
  ]);
  final String message;
  @override
  String toString() => message;
}

/// An auth request failed for a reason other than the member's input:
/// offline, a timeout, or a server error. [message] is safe to show.
class AuthRequestException implements Exception {
  const AuthRequestException([
    this.message = 'Something went wrong. Please try again.',
  ]);
  final String message;
  @override
  String toString() => message;
}

// ── Abstract interface ────────────────────────────────────────────────────────

/// The app's auth contract. `ApiAuthRepository` (the Kharis API) is the
/// implementation; tests substitute fakes without touching callers.
abstract class AuthRepository {
  Future<User> login(String email, String password);

  Future<User> register({
    required String email,
    required String password,
    required String displayName,
    required String role,
  });

  /// Starts a guest session kept on this device only: no account and no
  /// network call. Signing in later replaces it.
  Future<User> loginAsGuest();

  Future<void> logout();

  /// Emails a password-reset link to [email].
  ///
  /// Throws [InvalidCredentialsException] with a readable message when the
  /// address is malformed. An unknown address completes normally so the
  /// screen cannot be used to probe which emails have accounts.
  Future<void> sendPasswordResetEmail(String email);

  /// Whether the signed-in account signs in with email + password, so
  /// [deleteAccount] needs the password.
  bool get usesPasswordSignIn;

  /// Permanently deletes the signed-in account, which also signs out. The
  /// backend confirms it with [password].
  ///
  /// Throws [InvalidCredentialsException] when the password is wrong (or
  /// the session has expired), and [RecentLoginRequiredException] when the
  /// backend wants a password that was not given: retry with one.
  Future<void> deleteAccount({String? password});

  User? get currentUser;
  bool get isAuthenticated;
  Stream<User?> get authStateChanges;
}
