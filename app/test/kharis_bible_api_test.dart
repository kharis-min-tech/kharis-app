import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/core/constants/bible_books.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/features/home/data/kharis_bible_api.dart';

/// Answers by path, from YouVersion and the Kharis API alike; a path with no
/// answer is a 404.
class _Server {
  _Server(this.answers);

  final Map<String, Object> answers;
  final requests = <RequestOptions>[];

  Dio get dio => Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          final body = answers[options.uri.path];
          if (body != null) {
            handler.resolve(Response(requestOptions: options, data: body));
            return;
          }
          handler.reject(
            DioException.badResponse(
              statusCode: 404,
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 404),
            ),
          );
        },
      ),
    );
}

const _youVersion = {
  'data': [
    {'id': 111, 'abbreviation': 'NIV', 'title': 'New International Version'},
    // Never listed twice, even if YouVersion licenses it later.
    {'id': 1, 'abbreviation': 'KJV', 'title': 'KJV from YouVersion'},
  ],
};

const _versions = {
  'status': true,
  'data': [
    {
      'code': 'KJV',
      'title': 'King James Version',
      'audio': {
        'drama': ['OT', 'NT'],
      },
      'video': true,
    },
    {
      'code': 'NKJV',
      'title': 'New King James Version',
      'audio': {
        'plain': ['NT'],
      },
      'video': false,
    },
    {
      'code': 'NLT',
      'title': 'New Living Translation',
      'audio': {
        'drama': ['OT', 'NT'],
      },
      'video': false,
    },
    {'code': 'XYZ', 'title': 'One this app does not know'},
  ],
};

void main() {
  setUp(() => BibleRepository.retryDelay = Duration.zero);

  test('lists the YouVersion versions, then the Kharis ones, once each, with '
      'what they offer', () async {
    final server = _Server({
      '/v1/bibles': _youVersion,
      '/api/bible/versions': _versions,
    });
    final repo = BibleRepository(dio: server.dio, appKey: 'test');
    final versions = await repo.getBibles();

    expect(versions.map((v) => v.id), [111, 1, 114, 116]);
    expect(versions[1].title, 'King James Version');
    expect(versions[0].audio, isEmpty);
    expect(versions[1].audio, {Testament.old, Testament.newTestament});
    expect(versions[1].hasFilms, isTrue);
    expect(versions[2].audio, {Testament.newTestament});
    expect(versions[2].hasFilms, isFalse);
    expect(repo.versionsIncomplete, isFalse);
  });

  test('while the Kharis API is down the rest are offered, and it is asked '
      'again', () async {
    final server = _Server({'/v1/bibles': _youVersion});
    final repo = BibleRepository(dio: server.dio, appKey: 'test');

    expect((await repo.getBibles()).map((v) => v.id), [111]);
    expect(repo.versionsIncomplete, isTrue);

    server.answers['/api/bible/versions'] = _versions;
    expect((await repo.getBibles()).map((v) => v.id), [111, 1, 114, 116]);
    expect(repo.versionsIncomplete, isFalse);
  });

  test('a chapter keeps its headings, poetry, verses and footnotes', () async {
    final server = _Server({
      '/api/bible/ESV/PSA/23': {
        'data': {
          'copyright': 'ESV copyright',
          'blocks': [
            {
              'style': 's',
              'segments': [
                {'verse': null, 'text': 'A heading', 'notes': <String>[]},
              ],
            },
            {
              'style': 'q2',
              'segments': [
                {
                  'verse': 1,
                  'text': 'A line',
                  'notes': ['Or a row'],
                },
              ],
            },
          ],
        },
      },
    });
    final repo = BibleRepository(dio: server.dio, appKey: '');
    final passage = await repo.getPassage('PSA.23', bibleId: 59);

    expect(passage.bibleAbbreviation, 'ESV');
    expect(passage.copyright, 'ESV copyright');
    expect(passage.blocks.first.isHeading, isTrue);
    expect(passage.blocks.last.poetryIndent, 1);
    expect(passage.blocks.last.segments.single.verse, 1);
    expect(passage.blocks.last.segments.single.notes, ['Or a row']);

    // The YouVersion key goes to YouVersion only.
    expect(
      server.requests.single.headers.keys,
      isNot(contains('x-yvp-app-key')),
    );
  });

  test('books come in canon order with verse counts', () async {
    final server = _Server({
      '/api/bible/KJV/books': {
        'data': [
          {
            'usfm': 'JHN',
            'testament': 'NT',
            'chapters': [1, 2, 3],
            'verseCounts': [
              [3, 36],
            ],
          },
        ],
      },
    });
    final books = await BibleRepository(
      dio: server.dio,
      appKey: '',
    ).getBooks(1);
    expect(books.single.title, 'John');
    expect(books.single.chapters, [1, 2, 3]);
    expect(books.single.verseCounts, {3: 36});
  });

  test('audio says which verse is being read', () async {
    final server = _Server({
      '/api/bible/KJV/JHN/3/audio': {
        'data': {
          'url': 'https://cdn.example/a.mp3',
          'style': 'drama',
          'styles': ['drama', 'plain'],
          'verses': [
            {'verse': 1, 'start': 2.1},
            {'verse': 2, 'start': 9.24},
          ],
        },
      },
    });
    final audio = await BibleRepository(dio: server.dio, appKey: '').getAudio(
      const BibleLocation('JHN', 3),
      bibleId: 1,
      style: BibleAudioStyle.drama,
    );
    expect(server.requests.single.uri.queryParameters, {'style': 'drama'});
    expect(audio.styles, [BibleAudioStyle.drama, BibleAudioStyle.plain]);
    expect(audio.verseAt(const Duration(seconds: 1)), isNull);
    expect(audio.verseAt(const Duration(milliseconds: 2100)), 1);
    expect(audio.verseAt(const Duration(seconds: 9)), 1);
    expect(audio.verseAt(const Duration(seconds: 60)), 2);
  });

  test('film playlists open on the Kharis API host', () async {
    final server = _Server({
      '/api/bible/KJV/JHN/3/videos': {
        'data': {
          'copyright': 'Film copyright',
          'videos': [
            {
              'verseStart': 1,
              'verseEnd': 21,
              'playlist': '/api/bible/video/SET/JHN-3-1-21/playlist.m3u8',
            },
          ],
        },
      },
    });
    final films = await BibleRepository(
      dio: server.dio,
      appKey: '',
    ).getFilms(const BibleLocation('JHN', 3), bibleId: 1);
    expect(films.single.playlist.host, server.requests.single.uri.host);
    expect(
      films.single.playlist.path,
      '/api/bible/video/SET/JHN-3-1-21/playlist.m3u8',
    );
    expect(films.single.copyright, 'Film copyright');
  });
}
