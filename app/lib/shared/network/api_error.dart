import 'package:dio/dio.dart';

/// The one place the app turns a Kharis API failure into what the member
/// sees, and decides when a failure ends the session.
///
/// Rules:
/// - **401 on a signed-in request**: the sign-in is no longer valid (expired,
///   password changed, account deleted). The session ends and the app goes
///   to sign-in. See [isSessionExpiry] and [SessionExpiryInterceptor].
/// - **401 from sign-in or sign-up** is not a sign-out: wrong details, or the
///   email already has an account. The message is shown.
/// - **403**: not allowed, or a wrong password. The message is shown; the
///   session stays.
/// - **429**: too many attempts; the member is asked to wait a minute.
/// - Otherwise the API's `message` (or `error`) is shown when there is one.
abstract final class ApiError {
  static const tooManyAttempts =
      'Too many attempts. Please wait a minute and try again.';
  static const offline = 'No internet connection. Check it and try again.';
  static const generic = 'Something went wrong. Please try again.';
  static const sessionExpired =
      'Your session has ended. Please sign in again.';

  /// The API's own explanation: `message`, else `error`, if either is text.
  static String? messageOf(Object? body) {
    if (body is! Map) return null;
    for (final key in const ['message', 'error']) {
      final value = body[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  /// The HTTP status of [error], if it came with a response.
  static int? statusOf(Object error) =>
      error is DioException ? error.response?.statusCode : null;

  /// Whether [error], from a request sent with the session token, means the
  /// sign-in is no longer valid.
  static bool isSessionExpiry(Object error) => statusOf(error) == 401;

  /// What to tell the member about [error]. [fallback] is used when the API
  /// gave no message.
  static String describe(Object error, {String? fallback}) {
    if (error is! DioException) return fallback ?? generic;
    final status = error.response?.statusCode;
    if (status == 429) return tooManyAttempts;
    final message = messageOf(error.response?.data);
    if (message != null && status != null && status < 500) return message;
    switch (error.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return offline;
      default:
        return message ?? fallback ?? generic;
    }
  }
}

/// Ends the session when a signed-in request answers 401. Added to every
/// client that sends the session token; never to the sign-in, sign-up and
/// password-reset client, where a 401 only means wrong details.
class SessionExpiryInterceptor extends Interceptor {
  SessionExpiryInterceptor(this.onExpired);

  /// Called once per 401; it clears the session and goes to sign-in.
  final void Function() onExpired;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (ApiError.isSessionExpiry(err)) onExpired();
    handler.next(err);
  }
}

/// Who to tell when a signed-in request finds the session has ended. The
/// auth repository registers itself here; the HTTP clients that send the
/// token call it through [SessionExpiryInterceptor].
abstract final class SessionExpiry {
  static void Function()? _handler;

  /// Registers [handler]; returns a function that unregisters it.
  static void Function() register(void Function() handler) {
    _handler = handler;
    return () {
      if (_handler == handler) _handler = null;
    };
  }

  /// Reports that the session token was refused.
  static void report() => _handler?.call();
}
