import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/features/home/data/youversion_cache.dart';

class _Server implements HttpClientAdapter {
  _Server(this.headers, {this.status = 200});

  Map<String, List<String>> headers;
  int status;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({
      'data': [
        {'call': ++calls},
      ],
    }),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
      ...headers,
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory folder;
  var name = 0;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('yv_cache');
    Hive.init(folder.path);
    name++;
  });
  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  /// A client as after a fresh launch: same store, nothing in memory.
  Dio launch(_Server server) => Dio()
    ..httpClientAdapter = server
    ..interceptors.add(
      YouVersionCache(open: () => Hive.openLazyBox<dynamic>('replies$name')),
    );

  const list = '${AppURL.baseUrl}${AppURL.youVersion}/bibles?language=';

  Future<int> ask(Dio dio, [String url = '${list}en']) async {
    final reply = await dio.get<Map<String, dynamic>>(url);
    // The shape the repository reads.
    final call = (reply.data!['data'] as List)
        .cast<Map<String, dynamic>>()
        .single['call'];
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return call as int;
  }

  test('a reply is reused after a relaunch while max-age lasts, each address '
      'on its own', () async {
    final server = _Server({
      'cache-control': ['public, max-age=86400'],
    });
    expect(await ask(launch(server)), 1);
    expect(await ask(launch(server)), 1);
    expect(await ask(launch(server), '${list}yo'), 2);
    expect(server.calls, 2);
  });

  test('a reply that may not be reused is asked for again', () async {
    for (final headers in <Map<String, List<String>>>[
      {},
      {
        'cache-control': ['no-store, max-age=60'],
      },
      {
        'cache-control': ['public'],
      },
      {
        'cache-control': ['public, max-age=60'],
        'age': ['60'],
      },
    ]) {
      name++;
      final server = _Server(headers);
      await ask(launch(server));
      await ask(launch(server));
      expect(server.calls, 2, reason: '$headers');
    }
  });

  test('an expired reply is deleted from the device', () async {
    final server = _Server({
      'cache-control': ['public, max-age=1'],
    });
    await ask(launch(server));
    final box = await Hive.openLazyBox<dynamic>('replies$name');
    expect(box.length, 1);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    server.headers = {};
    expect(await ask(launch(server)), 2);
    expect(box.length, 0);
  });

  test('errors and other hosts are never kept', () async {
    const headers = {
      'cache-control': ['public, max-age=60'],
    };
    final limited = _Server(headers, status: 429);
    for (var i = 0; i < 2; i++) {
      await expectLater(ask(launch(limited)), throwsA(isA<DioException>()));
    }
    expect(limited.calls, 2);

    final other = _Server(headers);
    await ask(launch(other), 'https://example.org/a');
    await ask(launch(other), 'https://example.org/a');
    expect(other.calls, 2);
  });

  test('without a working store it asks the network', () async {
    final server = _Server({
      'cache-control': ['public, max-age=60'],
    });
    final dio = Dio()
      ..httpClientAdapter = server
      ..interceptors.add(
        YouVersionCache(open: () => throw StateError('no disk')),
      );
    expect(await ask(dio), 1);
    expect(await ask(dio), 2);
  });
}
