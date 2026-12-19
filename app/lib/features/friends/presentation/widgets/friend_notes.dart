import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/ui/components/components.dart';

import '../../providers/friends_providers.dart';

/// Opens what a friend's note is on: the verse in the reader (pushed, so
/// Back returns here) or the message at that moment.
void openFriendNote(BuildContext context, FriendNoteItem note) {
  if (note.isVerse) {
    context.push(note.path);
  } else {
    context.go(note.path);
  }
}

/// Friends' notes on verses and messages as a row of post-its to swipe
/// through, each with who wrote it and what it is on. Tapping one opens it.
class FriendNotesStrip extends StatelessWidget {
  const FriendNotesStrip({super.key, required this.notes});

  final List<FriendNoteItem> notes;

  static const double _width = 220;

  @override
  Widget build(BuildContext context) {
    final lines = MediaQuery.textScalerOf(context).scale(10) > 11.5 ? 2 : 3;
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(150) + 24,
      child: ListView.separated(
        key: const Key('friends-notes-strip'),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.gutter,
          vertical: KSpace.md,
        ),
        itemCount: notes.length,
        separatorBuilder: (_, _) => const SizedBox(width: KSpace.x3),
        itemBuilder: (context, i) {
          final note = notes[i];
          return Align(
            alignment: Alignment.topCenter,
            child: KPostItNote(
              key: Key('friends-note-$i'),
              alt: true,
              width: _width,
              maxLines: lines,
              angle: i.isEven ? -0.025 : 0.025,
              label: '${note.friend.firstName} · ${note.title}',
              text: note.text,
              onTap: () => openFriendNote(context, note),
            ),
          );
        },
      ),
    );
  }
}

/// One friend's notes on verses and messages, one under another: each a
/// post-it hung from a pencil line, leaning left and right in turn.
class FriendNotesList extends StatelessWidget {
  const FriendNotesList({super.key, required this.notes});

  final List<FriendNoteItem> notes;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, note) in notes.indexed) ...[
          SizedBox(
            height: 24,
            child: IgnorePointer(
              child: CustomPaint(
                painter: KSketchLinePainter(
                  from: Offset(i.isEven ? 30 : 120, 0),
                  to: Offset(i.isEven ? 70 : 90, 22),
                  color: k.muted.withValues(alpha: 0.4),
                  seed: i + 3,
                ),
              ),
            ),
          ),
          Align(
            alignment: i.isEven
                ? AlignmentDirectional.centerStart
                : AlignmentDirectional.centerEnd,
            child: KPostItNote(
              key: Key('friend-note-$i'),
              alt: true,
              width: 260,
              maxLines: 3,
              angle: i.isEven ? -0.02 : 0.02,
              label: '${note.isVerse ? 'Verse' : 'Message'} · ${note.title}',
              text: note.text,
              onTap: () => openFriendNote(context, note),
            ),
          ),
        ],
      ],
    );
  }
}
