import 'package:dio/dio.dart';
import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/network/network_request.dart';

/// The Kharis API's account endpoints (`{AppURL.baseUrl}auth/*`,
/// `users/me`, `users/devices`). Authenticated calls send the session token
/// that [UserTokenManager] holds; see [HeaderInterceptor].
///
/// Thin on purpose: it only speaks HTTP. Session state, parsing and error
/// mapping live in `ApiAuthRepository`.
class AuthApi {
  AuthApi({HttpService? http, HttpService? authorizedHttp})
    : _http = http ?? HttpService(baseUrl: AppURL.baseUrl),
      _authorized =
          authorizedHttp ??
          HttpService(baseUrl: AppURL.baseUrl, hasAuthorization: true);

  final HttpService _http;
  final HttpService _authorized;

  /// `{email, displayName, password, firstName?, lastName?}`. Never `role`.
  Future<Response> register(Map<String, dynamic> body) =>
      _http.post(AppURL.registerUser, data: body);

  Future<Response> login({required String email, required String password}) =>
      _http.post(
        AppURL.loginUser,
        data: {'email': email, 'password': password},
      );

  Future<Response> logout() => _authorized.post(AppURL.logoutUser);

  Future<Response> forgotPassword(String email) =>
      _http.post(AppURL.forgotPassword, data: {'email': email});

  /// [code] stays a string: an 8-digit code can start with 0.
  Future<Response> resetPassword({
    required String email,
    required String code,
    required String password,
  }) => _http.post(
    AppURL.resetPassword,
    data: {'email': email, 'code': code, 'password': password},
  );

  /// The 6-digit code from the sign-up email.
  Future<Response> verifyEmail(String code) =>
      _authorized.post(AppURL.verifyEmail, data: {'code': code});

  Future<Response> resendVerification() =>
      _authorized.post(AppURL.resendVerification);

  Future<Response> me() => _authorized.getRequest(AppURL.user);

  Future<Response> updateMe(Map<String, dynamic> body) =>
      _authorized.patch(AppURL.user, data: body);

  /// Deletes the account; the API confirms it with the member's [password].
  Future<Response> deleteMe({String? password}) => _authorized.delete(
    AppURL.user,
    data: password == null ? null : {'password': password},
  );

  /// Uploads a profile image as multipart field `file`; answers
  /// `data: {url}`. Saving it is a separate `PATCH users/me {imageUrl}`.
  Future<Response> uploadProfileImage(FormData form) =>
      _authorized.post(AppURL.profileImage, data: form);

  Future<Response> addDevice({
    required String deviceToken,
    required String platform,
  }) => _authorized.post(
    AppURL.deviceToken,
    data: {'deviceToken': deviceToken, 'platform': platform},
  );

  Future<Response> devices() => _authorized.getRequest(AppURL.deviceToken);

  Future<Response> removeDevice(String id) =>
      _authorized.delete(AppURL.device(id));

  Future<Response> notifications() =>
      _authorized.getRequest(AppURL.notifications);

  Future<Response> markNotificationRead(String id) =>
      _authorized.patch(AppURL.notificationRead(id));
}
