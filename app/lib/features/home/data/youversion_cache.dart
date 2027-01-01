import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:kharis_app/core/constants/api_config.dart';

/// Reuses YouVersion replies on this device for exactly as long as their
/// `Cache-Control` header allows, as YouVersion asks of apps, so a chapter
/// opened today opens again at once.
///
/// Expired replies are deleted, never shown: publishers license Bible text for
/// display, not for keeping. Any trouble with the store means asking the
/// network, as if there were no cache.
class YouVersionCache extends Interceptor {
  YouVersionCache({Future<LazyBox<dynamic>> Function()? open})
    : _open = open ?? (() => Hive.openLazyBox<dynamic>('youversion_replies'));

  final Future<LazyBox<dynamic>> Function() _open;
  Future<LazyBox<dynamic>?>? _box;

  static bool _isYouVersion(RequestOptions options) =>
      options.method == 'GET' &&
      '${options.uri}'.startsWith('${AppURL.baseUrl}${AppURL.youVersion}/');

  Future<LazyBox<dynamic>?> _store() => _box ??= () async {
    try {
      final box = await _open();
      for (final key in box.keys.toList()) {
        if (_fresh(await box.get(key)) == null) await box.delete(key);
      }
      return box;
    } on Object {
      return null;
    }
  }();

  /// The body of [entry] while it may still be used.
  static String? _fresh(Object? entry) => switch (entry) {
    {'until': final int until, 'body': final String body}
        when DateTime.now().millisecondsSinceEpoch < until =>
      body,
    _ => null,
  };

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_isYouVersion(options)) return handler.next(options);
    Object? data;
    try {
      final body = _fresh(await (await _store())?.get('${options.uri}'));
      if (body != null) data = jsonDecode(body);
    } on Object {
      data = null;
    }
    if (data == null) return handler.next(options);
    handler.resolve(
      Response<dynamic>(requestOptions: options, statusCode: 200, data: data),
    );
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    handler.next(response);
    final options = response.requestOptions;
    if (!_isYouVersion(options) || response.statusCode != 200) return;
    final life = _lifetime(response.headers);
    if (life <= Duration.zero || response.data is! Map) return;
    try {
      await (await _store())?.put('${options.uri}', {
        'until': DateTime.now().add(life).millisecondsSinceEpoch,
        'body': jsonEncode(response.data),
      });
    } on Object {
      // Not kept; the next request asks the network.
    }
  }

  /// How long a reply may be reused: `max-age` less the `Age` it already has.
  static Duration _lifetime(Headers headers) {
    final control = (headers['cache-control'] ?? const [])
        .join(',')
        .toLowerCase();
    if (control.contains('no-store') || control.contains('no-cache')) {
      return Duration.zero;
    }
    final maxAge = RegExp(r'(?:^|[\s,])max-age=(\d+)').firstMatch(control);
    if (maxAge == null) return Duration.zero;
    final age = int.tryParse(headers.value('age') ?? '') ?? 0;
    return Duration(seconds: int.parse(maxAge[1]!) - age);
  }
}
