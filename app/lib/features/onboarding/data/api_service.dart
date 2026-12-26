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

  Future<Response> me() => _authorized.getRequest(AppURL.user);

  Future<Response> updateMe(Map<String, dynamic> body) =>
      _authorized.patch(AppURL.user, data: body);

  /// Deletes the account; the API confirms it with the member's [password].
  Future<Response> deleteMe({String? password}) => _authorized.delete(
    AppURL.user,
    data: password == null ? null : {'password': password},
  );

  Future<Response> addDevice({
    required String deviceToken,
    required String platform,
  }) => _authorized.post(
    AppURL.deviceToken,
    data: {'deviceToken': deviceToken, 'platform': platform},
  );

  Future<Response> removeDevice({String? deviceToken}) => _authorized.delete(
    AppURL.deviceToken,
    data: deviceToken == null ? null : {'deviceToken': deviceToken},
  );
}
