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
    test('goes after what the member added, before the rest', () {
      final q = queue.add(sermon(8)).add(sermon(9));
      expect(ids(q), ['s1', 's2', 's3', 's8', 's9', 's4', 's5']);
      expect(q.current.id, 's3');
      expect([for (final s in q.yours) s.id], ['s8', 's9']);
      expect([for (final s in q.rest) s.id], ['s4', 's5']);
    });

    test('a message already added keeps its place', () {
      final q = queue.add(sermon(8)).add(sermon(9));
      expect(q.add(sermon(8)), same(q));
    });

    test('one from the rest of the list becomes the member\'s own', () {
      final q = queue.add(library[4]);
      expect(ids(q), ['s1', 's2', 's3', 's5', 's4']);
      expect([for (final s in q.yours) s.id], ['s5']);
    });

    test('an earlier message comes round again', () {
      final q = queue.add(library[0]);
      expect(ids(q), ['s2', 's3', 's1', 's4', 's5']);
      expect(q.current.id, 's3');
    });

    test('the current message is left alone', () {
      expect(queue.add(library[2]), same(queue));
    });
  });

  group('your queue', () {
    // s1 s2 [s3] (s8 s9) s4 s5
    final mine = queue.add(sermon(8)).add(sermon(9));
    List<String> yours(PlaybackQueue q) => [for (final s in q.yours) s.id];

    test('Play next goes to the head of it', () {
      expect(yours(mine.playNext(sermon(7))), ['s7', 's8', 's9']);
    });

    test('shrinks as it plays, and is gone past its end', () {
      expect(yours(mine.moveTo(3)), ['s9']);
      expect(yours(mine.moveTo(4)), isEmpty);
      expect(yours(mine.moveTo(6)), isEmpty);
    });

    test('Previous: the message stepped back over plays first again', () {
      final q = mine.moveTo(1);
      expect(yours(q), ['s3', 's8', 's9']);
      expect([for (final s in q.rest) s.id], ['s4', 's5']);
    });

    test('with nothing added, going back adds nothing', () {
      expect(yours(queue.moveTo(1)), isEmpty);
    });

    test('jumping into the rest of the list keeps it next', () {
      final (ready, at) = mine.jumpingTo(6);
      final q = ready.moveTo(at);
      expect(q.current.id, 's5');
      expect(yours(q), ['s8', 's9']);
      expect(ids(q), ['s1', 's2', 's3', 's4', 's5', 's8', 's9']);
    });

    test('jumping within it plays on from there', () {
      final (ready, at) = mine.jumpingTo(4);
      expect(ready, same(mine));
      expect(ready.moveTo(at).current.id, 's9');
    });

    test('clears on its own, and so does the rest', () {
      expect(ids(mine.clearYours()), ['s1', 's2', 's3', 's4', 's5']);
      expect(ids(mine.clearRest()), ['s1', 's2', 's3', 's8', 's9']);
      expect(queue.clearYours(), same(queue));
      expect(mine.clearYours().clearRest().hasNext, isFalse);
    });

    test('carries over to a new launch, without the message launched', () {
      final q = PlaybackQueue.from(
        sermon(9),
        [sermon(9), sermon(20)],
        null,
        'Grace',
      ).carrying(mine.yours);
      expect(ids(q), ['s9', 's8', 's20']);
      expect(yours(q), ['s8']);
      expect(q.title, 'Grace');
    });

    test('is found again in a plain list of the messages', () {
      final q = PlaybackQueue.from(library[2], mine.items);
      expect(yours(q.marking({'s8', 's9'})), ['s8', 's9']);
      expect(q.marking(const {}).queued, 0);
    });

    test('reordering keeps it apart from the rest', () {
      expect(yours(mine.move(4, 3)), ['s9', 's8']);
      expect(yours(mine.move(3, 6)), ['s9']);
      expect(yours(mine.move(6, 3)), ['s5', 's8', 's9']);
    });
  });

  group('Autoplay\'s pick', () {
    final picked = queue.withPick(sermon(9));

    test('is last, and not part of the rest', () {
      expect(picked.pick?.id, 's9');
      expect([for (final s in picked.rest) s.id], ['s4', 's5']);
      expect(ids(picked.clearRest()), ['s1', 's2', 's3', 's9']);
      expect(picked.clearRest().pick?.id, 's9');
    });

    test('added messages go before it', () {
      expect(ids(picked.add(sermon(8))), [
        's1',
        's2',
        's3',
        's8',
        's4',
        's5',
        's9',
      ]);
      expect(picked.add(sermon(8)).pick?.id, 's9');
    });

    test('is an ordinary message once added, removed or playing', () {
      expect(picked.add(sermon(9)).pick, isNull);
      expect([for (final s in picked.add(sermon(9)).yours) s.id], ['s9']);
      expect(picked.removeAt(5).pick, isNull);
      expect(picked.moveTo(5).pick, isNull);
      final (ready, at) = picked.add(sermon(8)).jumpingTo(6);
      expect(ready.pick, isNull);
      expect(ready.moveTo(at).current.id, 's9');
      expect([for (final s in ready.moveTo(at).yours) s.id], ['s8']);
    });

    test('gives way to another, or to none', () {
      expect(picked.withPick(sermon(8)).pick?.id, 's8');
      expect(picked.withPick(sermon(8)).items, hasLength(6));
      expect(picked.withPick(null), queue);
      expect(queue.withPick(library[0]), queue, reason: 'already in it');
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
