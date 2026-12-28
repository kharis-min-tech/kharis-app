import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/notes/data/note_server_sync.dart';
import 'package:kharis_app/features/notes/data/notes_api.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/verse_marks_provider.dart';

import '../data/friend_models.dart';
import 'friends_providers.dart';

final notesApiProvider = Provider<NotesApi>((ref) => NotesApi());

/// The server's id for [ref]'s verse note.
String verseNoteId(VerseRef ref) => 'verse.${ref.usfm}';

/// [id] as a verse, when it is a verse note's id.
VerseRef? verseOfNoteId(String id) {
  final parts = id.split('.');
  if (parts.length != 4 || parts.first != 'verse') return null;
  final chapter = int.tryParse(parts[2]);
  final verse = int.tryParse(parts[3]);
  if (chapter == null || verse == null) return null;
  return VerseRef(parts[1], chapter, verse);
}

/// A message notepad or general note as the server keeps it.
ServerNote serverNoteOf(Note note) => ServerNote(
  id: note.id,
  kind: note.sermonId == null ? 'general' : 'message',
  body: note.body,
  createdAt: note.createdAt,
  updatedAt: note.updatedAt,
  messageId: note.sermonId,
  messageTitle: note.sermonTitle,
  positionMs: note.positionMs,
);

/// A verse note as the server keeps it.
ServerNote serverNoteOfVerse(VerseNote note) => ServerNote(
  id: verseNoteId(note.ref),
  kind: 'verse',
  body: note.body,
  createdAt: note.createdAt,
  updatedAt: note.updatedAt,
  book: note.ref.book,
  chapter: note.ref.chapter,
  verse: note.ref.verse,
  verseText: note.text,
  version: note.version,
);

/// Keeps the member's notes (message notepads, general notes and verse
/// notes) on the Kharis API while Friends is live and they are signed in,
/// so they follow them to a new phone and can be shared. Null otherwise:
/// notes then stay on this phone, as before. Watched by the app root.
final noteServerSyncProvider = Provider<NoteServerSync?>((ref) {
  if (ref.watch(friendsModeProvider) != FriendsMode.live) return null;
  final member = ref.watch(friendsMemberIdProvider);
  if (member == null) return null;
  final api = ref.watch(notesApiProvider);
  final local = ref.watch(localNoteStoreProvider);
  final verses = ref.watch(verseMarksRepositoryProvider);
  final cache = ref.watch(cacheServiceProvider);

  final sync = NoteServerSync(
    readLocal: () => [
      for (final n in local.list()) serverNoteOf(n),
      for (final n in verses.notes()) serverNoteOfVerse(n),
    ],
    writeLocal: (note) async {
      if (note.kind == 'verse') {
        final at = verseOfNoteId(note.id);
        if (at == null) return;
        verses.saveNote(
          at,
          note.body,
          text: note.verseText ?? '',
          version: note.version ?? '',
        );
        return;
      }
      await local.upsert(
        Note(
          id: note.id,
          sermonId: note.messageId,
          sermonTitle: note.messageTitle,
          positionMs: note.positionMs,
          body: note.body,
          createdAt: note.createdAt ?? note.updatedAt,
          updatedAt: note.updatedAt,
        ),
      );
    },
    deleteLocal: (id) async {
      final at = verseOfNoteId(id);
      if (at != null) {
        verses.deleteNote(at);
      } else {
        await local.delete(id);
      }
    },
    fetch: () async => [
      for (final raw in (NotesApi.data(await api.list()) as List? ?? const []))
        ?ServerNote.fromApi(raw),
    ],
    save: (note) => api.save(note.id, note.toApi()),
    remove: (id) => api.delete(id),
    load: () => cache.getPreference<Object?>('notes_synced.$member', null),
    store: (json) => cache.cachePreference('notes_synced.$member', json),
  );

  final changes = local.watch().skip(1).listen((_) => sync.schedulePush());
  void versesChanged() => sync.schedulePush();
  verses.changes.addListener(versesChanged);
  ref.onDispose(() {
    unawaited(changes.cancel());
    verses.changes.removeListener(versesChanged);
    sync.dispose();
  });
  unawaited(sync.pull());
  return sync;
});

/// Who a note is shared with.
typedef NoteSharing = ({bool all, Set<String> friendIds});

/// Shares a note with every friend (`all`) or the friends in `friendIds`;
/// both empty makes it private. Sends the note first, so a note written a
/// moment ago can be shared.
final noteSharerProvider =
    Provider<
      Future<void> Function(
        String id, {
        required bool all,
        Set<String> friendIds,
      })
    >((ref) {
      return (id, {required all, friendIds = const {}}) async {
        await ref.read(noteServerSyncProvider)?.push();
        await ref
            .read(notesApiProvider)
            .setSharing(id, all: all, friendIds: friendIds.toList());
        ref.invalidate(noteSharingProvider(id));
      };
    });

/// Who the member's note [id] is shared with, from the server. Nothing
/// while Friends is not live.
final noteSharingProvider = FutureProvider.autoDispose
    .family<NoteSharing, String>((ref, id) async {
      if (ref.watch(friendsModeProvider) != FriendsMode.live) {
        return (all: false, friendIds: <String>{});
      }
      final list = NotesApi.data(await ref.watch(notesApiProvider).list());
      for (final raw in (list as List? ?? const [])) {
        if (raw is Map && raw['id'] == id) {
          return (
            all: raw['shareAll'] == true,
            friendIds: {...?(raw['sharedWith'] as List?)?.whereType<String>()},
          );
        }
      }
      return (all: false, friendIds: <String>{});
    });

/// A note a friend shared, as the server sends it, with the friend.
typedef SharedNote = ({Friend friend, ServerNote note});

/// Notes friends shared with the member, by message, chapter or friend.
/// Live only; sample notes come from `sample_friends.dart`.
final sharedNotesProvider = FutureProvider.autoDispose
    .family<
      List<SharedNote>,
      ({String? messageId, String? book, int? chapter, String? friendId})
    >((ref, query) async {
      if (ref.watch(friendsModeProvider) != FriendsMode.live) return const [];
      final response = await ref
          .watch(notesApiProvider)
          .friendsNotes(
            messageId: query.messageId,
            book: query.book,
            chapter: query.chapter,
            friendId: query.friendId,
          );
      return [
        for (final raw in (NotesApi.data(response) as List? ?? const []))
          if (raw is Map)
            if ((ServerNote.fromApi(raw), raw['friend']) case (
              final note?,
              final Map friend,
            ))
              if (friend['id'] case final String id)
                (
                  friend: Friend(
                    id: id,
                    name: '${friend['name'] ?? 'A friend'}',
                    status: FriendStatus.friend,
                    since: note.updatedAt,
                    campus: friend['branch'] as String?,
                    imageUrl: friend['imageUrl'] as String?,
                  ),
                  note: note,
                ),
      ];
    });
