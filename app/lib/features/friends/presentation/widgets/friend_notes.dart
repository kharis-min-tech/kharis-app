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

/// How many notes show before the rest scroll.
const int kFriendNotesShown = 4;

/// Friends' notes on verses and messages, newest at the top: who wrote it,
/// what it is on, and the start of the note. Past [kFriendNotesShown] the
/// rest scroll inside the list. Tapping one opens it. [showWho] leaves out
/// the friend's name on their own page.
class FriendNotesFeed extends StatefulWidget {
  const FriendNotesFeed({super.key, required this.notes, this.showWho = true});

  final List<FriendNoteItem> notes;
  final bool showWho;

  @override
  State<FriendNotesFeed> createState() => _FriendNotesFeedState();
}

class _FriendNotesFeedState extends State<FriendNotesFeed> {
  /// The list's own: the scrollbar always shows, so it needs one.
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notes = widget.notes;
    final showWho = widget.showWho;
    final rows = KListGroup(
      key: const Key('friends-notes'),
      children: [
        for (final (i, note) in notes.indexed)
          KListRow(
            key: Key('friends-note-$i'),
            title: showWho
                ? '${note.friend.firstName} \u00b7 ${note.title}'
                : '${note.isVerse ? 'Verse' : 'Message'} \u00b7 ${note.title}',
            meta: note.text,
            leading: showWho
                ? KAvatar(
                    initial: note.friend.initial,
                    imageUrl: note.friend.imageUrl,
                  )
                : KIconTile(note.isVerse ? KIcons.bookOpen : KIcons.messages),
            showChevron: true,
            onTap: () => openFriendNote(context, note),
          ),
      ],
    );
    if (notes.length <= kFriendNotesShown) return rows;
    // Four rows and the top of a fifth, so it is plain there is more.
    final row = MediaQuery.textScalerOf(context).scale(72);
    return ConstrainedBox(
      key: const Key('friends-notes-scroll'),
      constraints: BoxConstraints(maxHeight: row * (kFriendNotesShown + 0.5)),
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(controller: _scroll, child: rows),
      ),
    );
  }
}
