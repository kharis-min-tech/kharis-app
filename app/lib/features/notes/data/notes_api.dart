import 'package:dio/dio.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/shared/network/network_request.dart';

/// The Kharis API's notes endpoints (`notes`, `notes/{id}/sharing`,
/// `friends/notes`). Signed-in requests only.
class NotesApi {
  NotesApi({HttpService? http})
    : _http =
          http ?? HttpService(baseUrl: AppURL.baseUrl, hasAuthorization: true);

  final HttpService _http;

  /// `data` of a `{status, message, data}` answer.
  static Object? data(Response response) {
    final body = response.data;
    return body is Map ? body['data'] : body;
  }

  /// The member's notes.
  Future<Response> list() => _http.getRequest('notes');

  /// Creates or replaces the note the app calls [id].
  Future<Response> save(String id, Map<String, Object?> body) =>
      _http.put('notes/${Uri.encodeComponent(id)}', data: body);

  Future<Response> delete(String id) =>
      _http.delete('notes/${Uri.encodeComponent(id)}');

  /// Shares note [id] with every friend ([all]) or with [friendIds] only.
  Future<Response> setSharing(
    String id, {
    required bool all,
    List<String> friendIds = const [],
  }) => _http.put(
    'notes/${Uri.encodeComponent(id)}/sharing',
    data: {'all': all, 'friendIds': friendIds},
  );

  /// Notes friends shared with the member: on one message, one chapter, or
  /// by one friend.
  Future<Response> friendsNotes({
    String? messageId,
    String? book,
    int? chapter,
    String? friendId,
  }) => _http.getRequest(
    'friends/notes',
    queryParameters: {
      'messageId': ?messageId,
      'book': ?book,
      if (chapter != null) 'chapter': '$chapter',
      'friendId': ?friendId,
    },
  );
}
