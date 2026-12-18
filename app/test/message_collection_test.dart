import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/messages/presentation/message_list.dart';
import 'package:kharis_app/shared/models/sermon.dart';

/// The player's Explore links ("More from Book of Acts", "More from Awo
/// Antwi", "Seasonal") used to drop the listener on Messages' For you tab.
/// They now open that series, speaker or theme's own page.
void main() {
  Sermon s(
    String id, {
    String speaker = 'David Antwi',
    String? series,
    String? category,
    required int day,
  }) => Sermon(
    id: id,
    title: 'Message $id',
    speaker: speaker,
    audioUrl: 'https://cdn.example/$id.mp3',
    series: series,
    category: category,
    publishedAt: DateTime(2026, 1, day),
  );

  final library = [
    s('a1', series: 'Book of Acts', day: 1),
    s('a2', series: 'Book of Acts', day: 8),
    s('w1', speaker: 'Awo Antwi', category: 'Knowing God', day: 3),
    s('w2', speaker: 'Awo Antwi', category: 'Prayer & Fasting', day: 9),
    s('x', category: 'Prayer & Fasting', day: 5),
  ];

  test('a series lists part 1 first', () {
    final list = collectionMessages(library, (
      kind: MessageCollectionKind.series,
      name: 'Book of Acts',
    ));
    expect(list.map((m) => m.id), ['a1', 'a2']);
  });

  test('a speaker lists their messages, newest first', () {
    final list = collectionMessages(library, (
      kind: MessageCollectionKind.speaker,
      name: 'Awo Antwi',
    ));
    expect(list.map((m) => m.id), ['w2', 'w1']);
  });

  test('a theme lists its messages, newest first', () {
    final list = collectionMessages(library, (
      kind: MessageCollectionKind.topic,
      name: 'Prayer & Fasting',
    ));
    expect(list.map((m) => m.id), ['w2', 'x']);
  });

  test('a name with "&" survives the link', () {
    const collection = (
      kind: MessageCollectionKind.topic,
      name: 'Prayer & Fasting',
    );
    final uri = Uri.parse(messageCollectionLocation(collection));
    expect(uri.path, '/messages/collection');
    expect(messageCollectionFrom(uri.queryParameters), collection);
  });

  test('a link naming nothing is no collection', () {
    expect(messageCollectionFrom(const {}), isNull);
    expect(messageCollectionFrom(const {'series': '  '}), isNull);
  });
}
