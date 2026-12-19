import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/data/playback_queue.dart';
import 'package:kharis_app/shared/models/sermon.dart';

/// Play next, Add to queue, Remove and Move on the pure queue: the rules the
/// queue sheet and the engine both rely on.
void main() {
  Sermon sermon(int n) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s$n.mp3',
  );
  final library = [for (var n = 1; n <= 5; n++) sermon(n)];
  List<String> ids(PlaybackQueue q) => [for (final s in q.items) s.id];

  // s1 s2 [s3] s4 s5
  final queue = PlaybackQueue.from(library[2], library);

  test('earlier and upNext split the queue around the current message', () {
    expect([for (final s in queue.earlier) s.id], ['s1', 's2']);
    expect([for (final s in queue.upNext) s.id], ['s4', 's5']);
  });

  group('playNext', () {
    test('puts a new message straight after the current one', () {
      final q = queue.playNext(sermon(9));
      expect(ids(q), ['s1', 's2', 's3', 's9', 's4', 's5']);
      expect(q.current.id, 's3');
      expect(q.next?.id, 's9');
    });

    test('moves a message already coming up instead of repeating it', () {
      final q = queue.playNext(library[4]);
      expect(ids(q), ['s1', 's2', 's3', 's5', 's4']);
      expect(q.current.id, 's3');
    });

    test('moves an earlier message forward, keeping the current one', () {
      final q = queue.playNext(library[0]);
      expect(ids(q), ['s2', 's3', 's1', 's4', 's5']);
      expect(q.current.id, 's3');
      expect(q.index, 1);
    });

    test('the current message is left alone', () {
      expect(queue.playNext(library[2]), same(queue));
    });
  });

  group('add', () {
    test('appends a new message', () {
      final q = queue.add(sermon(9));
      expect(ids(q), ['s1', 's2', 's3', 's4', 's5', 's9']);
      expect(q.current.id, 's3');
    });

    test('a message already coming up keeps its place', () {
      expect(queue.add(library[3]), same(queue));
    });

    test('an earlier message moves to the end to play again', () {
      final q = queue.add(library[0]);
      expect(ids(q), ['s2', 's3', 's4', 's5', 's1']);
      expect(q.current.id, 's3');
    });

    test('the current message is left alone', () {
      expect(queue.add(library[2]), same(queue));
    });
  });

  group('removeAt', () {
    test('removing an upcoming message keeps the current one', () {
      final q = queue.removeAt(3);
      expect(ids(q), ['s1', 's2', 's3', 's5']);
      expect(q.current.id, 's3');
    });

    test('removing an earlier message shifts the index', () {
      final q = queue.removeAt(0);
      expect(q.index, 1);
      expect(q.current.id, 's3');
    });

    test('the current message cannot be removed', () {
      expect(queue.removeAt(2), same(queue));
    });
  });

  test('clearUpNext keeps everything up to the current message', () {
    final q = queue.clearUpNext();
    expect(ids(q), ['s1', 's2', 's3']);
    expect(q.current.id, 's3');
    expect(q.hasNext, isFalse);
    expect(q.clearUpNext(), same(q));
  });

  group('move', () {
    test('reorders Up next', () {
      final q = queue.move(4, 3);
      expect(ids(q), ['s1', 's2', 's3', 's5', 's4']);
      expect(q.current.id, 's3');
    });

    test('the current message stays current when others move around it', () {
      final q = queue.move(0, 4);
      expect(ids(q), ['s2', 's3', 's4', 's5', 's1']);
      expect(q.current.id, 's3');
      expect(q.index, 1);
    });
  });

  group('mergeLaunchList', () {
    Sermon videoOnly(String id) => Sermon(
      id: id,
      title: id,
      speaker: 'Pastor A',
      audioUrl: '',
      videoId: id,
    );
    bool isVideoOnly(Sermon s) => !s.hasAudio && s.hasVideo;
    List<String> merged(List<Sermon> engine, List<Sermon> launch) => [
      for (final s in PlaybackQueue.mergeLaunchList(
        engine,
        launch,
        isVideoOnly,
      ))
        s.id,
    ];

    // Launch list: s1 vA s2 s3 vB s4
    final launch = [
      library[0],
      videoOnly('vA'),
      library[1],
      library[2],
      videoOnly('vB'),
      library[3],
    ];

    test('puts video-only entries back where they were', () {
      expect(merged(library.sublist(0, 4), launch), [
        's1',
        'vA',
        's2',
        's3',
        'vB',
        's4',
      ]);
    });

    test('keeps the engine\'s edits: Play next, Remove and Move', () {
      // s3 moved before s2, s9 added, s4 removed. Each video-only entry
      // stays just before the entry it came before (vB: none left, so last).
      final engine = [library[0], library[2], library[1], sermon(9)];
      expect(merged(engine, launch), ['s1', 's3', 'vA', 's2', 's9', 'vB']);
    });

    test('a message added with Play next stays next', () {
      // Playing s2; s9 added with Play next.
      final engine = [
        library[0],
        library[1],
        sermon(9),
        library[2],
        library[3],
      ];
      expect(merged(engine, launch), [
        's1',
        'vA',
        's2',
        's9',
        's3',
        'vB',
        's4',
      ]);
    });

    test('a message the member removed does not come back', () {
      final engine = [library[0], library[1], library[3]];
      expect(merged(engine, launch), ['s1', 'vA', 's2', 'vB', 's4']);
    });

    test('a video-only entry leading the list stays first', () {
      final engine = [library[0]];
      expect(merged(engine, [videoOnly('v0'), library[0]]), ['v0', 's1']);
    });
  });

  test('edits never change equality rules: same ids and index are equal', () {
    expect(queue.playNext(sermon(9)).removeAt(3), queue);
  });
}
