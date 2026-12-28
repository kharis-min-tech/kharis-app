import 'package:dio/dio.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/network/network_request.dart';

/// The Kharis API's Friends endpoints (`friends/*`, `users/me/settings`,
/// `users/me/presence`, `plans/progress`). Signed-in requests only, so a 401
/// ends the session like any other (see `ApiError`).
///
/// Thin on purpose: it only speaks HTTP. Parsing lives in the repositories.
class FriendsApi {
  FriendsApi({HttpService? http})
    : _http =
          http ?? HttpService(baseUrl: AppURL.baseUrl, hasAuthorization: true);

  final HttpService _http;

  /// `data` of a `{status, message, data}` answer.
  static Object? data(Response response) {
    final body = response.data;
    return body is Map ? body['data'] : body;
  }

  /// `{code, people}`.
  Future<Response> friends() => _http.getRequest('friends');

  /// `{result, person}`, for [userId] or [code].
  Future<Response> sendRequest({String? userId, String? code}) =>
      _http.post('friends/requests', data: {'userId': ?userId, 'code': ?code});

  Future<Response> cancelRequest(String userId) =>
      _http.delete('friends/requests/${Uri.encodeComponent(userId)}');

  Future<Response> accept(String userId) =>
      _http.post('friends/${Uri.encodeComponent(userId)}/accept');

  Future<Response> decline(String userId) =>
      _http.post('friends/${Uri.encodeComponent(userId)}/decline');

  Future<Response> remove(String userId) =>
      _http.delete('friends/${Uri.encodeComponent(userId)}');

  Future<Response> markSeen(String userId) =>
      _http.post('friends/${Uri.encodeComponent(userId)}/seen');

  /// `{items, nextCursor}`.
  Future<Response> suggestions({String? cursor}) => _http.getRequest(
    'friends/suggestions',
    queryParameters: {'cursor': ?cursor},
  );

  Future<Response> dismissSuggestion(String userId) =>
      _http.post('friends/suggestions/${Uri.encodeComponent(userId)}/dismiss');

  Future<Response> suggestionsSeen(List<String> userIds) =>
      _http.post('friends/suggestions/seen', data: {'userIds': userIds});

  /// `{items, nextCursor}`.
  Future<Response> search(String query, {String? cursor}) => _http.getRequest(
    'friends/search',
    queryParameters: {'q': query, 'cursor': ?cursor},
  );

  /// Phone numbers in E.164 and emails; answers `{items}`.
  Future<Response> syncContacts({
    required List<String> phones,
    required List<String> emails,
  }) => _http.post(
    'friends/contacts',
    data: {'phones': phones, 'emails': emails},
  );

  Future<Response> contacts() => _http.getRequest('friends/contacts');

  Future<Response> forgetContacts() => _http.delete('friends/contacts');

  Future<Response> shares() => _http.getRequest('friends/shares');

  Future<Response> share(Map<String, Object?> body) =>
      _http.post('friends/shares', data: body);

  Future<Response> setLiked(String shareId, {required bool liked}) =>
      _http.patch(
        'friends/shares/${Uri.encodeComponent(shareId)}',
        data: {'liked': liked},
      );

  Future<Response> activity() => _http.getRequest('friends/activity');

  Future<Response> settings() => _http.getRequest('users/me/settings');

  Future<Response> updateSettings(Map<String, Object?> body) =>
      _http.patch('users/me/settings', data: body);

  /// The app is open, in [timeZone].
  Future<Response> presence({String? timeZone}) =>
      _http.post('users/me/presence', data: {'timeZone': ?timeZone});

  Future<Response> planProgress() => _http.getRequest('plans/progress');

  Future<Response> savePlanProgress(
    String planId, {
    required List<int> daysDone,
    required int length,
    DateTime? startedAt,
  }) => _http.put(
    'plans/progress/${Uri.encodeComponent(planId)}',
    data: {
      'daysDone': daysDone,
      'length': length,
      if (startedAt != null) 'startedAt': startedAt.toUtc().toIso8601String(),
    },
  );

  Future<Response> leavePlan(String planId) =>
      _http.delete('plans/progress/${Uri.encodeComponent(planId)}');
}
