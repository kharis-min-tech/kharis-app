import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:kharis_app/features/bible/presentation/bible_routes.dart';
import 'package:kharis_app/features/notes/data/notepad.dart';
import 'package:kharis_app/features/notes/presentation/note_anchor.dart';
import 'package:kharis_app/features/playlists/presentation/widgets/library_scaffold.dart';
import 'package:kharis_app/features/playlists/presentation/widgets/library_sheets.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/verse_marks_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'notepad_screen.dart';

/// My notes: what the member wrote on messages and on Bible verses. A
/// summary on ink, then Messages and Bible tabs. A message is a card with
/// its artwork and a timeline of the moments pinned in it, each playable
/// from its time. Bible notes are grouped by book, each verse above the
/// note written on it.
class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final notebook = ref.watch(notebookProvider);
    final verseNotes = ref.watch(verseNotesProvider);

    return LibraryScaffold(
      title: 'My notes',
      slivers: [
        notebook.when(
          loading: () => const LibrarySection(child: LibraryListSkeleton()),
          error: (_, _) => LibraryFill(
            child: KErrorState(
              message:
                  'Your notes didn’t load. Check your connection and '
                  'retry.',
              onRetry: () => ref.invalidate(notesProvider),
            ),
          ),
          data: (all) {
            // Only notes on messages; the Bible's are verse notes.
            final messages = [
              for (final e in all)
                if (e.isMessage) e,
            ];
            if (messages.isEmpty && verseNotes.isEmpty) {
              return const LibraryFill(
                child: KEmptyState(
                  icon: KIcons.note,
                  title: 'No notes yet',
                  hint:
                      'Tap Notes while you listen to a message, or tap a '
                      'verse in the Bible and add a note. They gather here.',
                ),
              );
            }
            final moments = messages.fold<int>(
              0,
              (n, e) => n + notepadMoments(e.notes).length,
            );
            return LibrarySection(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: KSpace.md),
                  _Summary(
                    messages: messages.length,
                    moments: moments,
                    verses: verseNotes.length,
                  ),
                  const SizedBox(height: KSpace.x3),
                  KTabs(
                    tabs: const ['Messages', 'Bible'],
                    currentIndex: _tab,
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                  const SizedBox(height: KSpace.x3),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: _tab == 0
                        ? _MessageNotes(
                            key: const Key('notes-messages'),
                            entries: messages,
                            onOpen: _open,
                            onPlay: _play,
                          )
                        : _BibleNotes(
                            key: const Key('notes-bible'),
                            notes: verseNotes,
                          ),
                  ),
                  const SizedBox(height: KSpace.section),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  /// A message's notepad.
  void _open(NotebookEntry entry) {
    Navigator.of(context).push<void>(
      // Rises like the other full-screen overlays, but only Close (or Save)
      // shuts it: a stray swipe must not throw away typing.
      KRisingRoute(
        dismissible: false,
        builder: (_) => NotepadScreen(
          messageKey: entry.messageKey!,
          notes: entry.notes,
          title: entry.title,
        ),
      ),
    );
  }

  Future<void> _play(String key, Duration position) async {
    final result = await NoteAnchor.play(ref, key, position);
    if (!mounted) return;
    if (result == NoteAnchorResult.started) {
      context.push('/player');
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(NoteAnchor.failureMessage(result)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// "Just now", "12 min ago", "3 h ago", "Yesterday", then "Sun 15 Nov"
/// (with the year once it is not this one).
String _editedLabel(DateTime at) {
  final now = DateTime.now();
  final age = now.difference(at);
  if (age.inSeconds < 60) return 'Just now';
  if (age.inMinutes < 60) return '${age.inMinutes} min ago';
  if (age.inHours < 24) return '${age.inHours} h ago';
  if (age.inDays == 1) return 'Yesterday';
  return DateFormat(
    at.year == now.year ? 'EEE d MMM' : 'd MMM yyyy',
  ).format(at);
}

String _time(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

// ── Summary ───────────────────────────────────────────────────────────────────

/// On ink: how many messages, moments and verses the member has notes on.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.messages,
    required this.moments,
    required this.verses,
  });

  final int messages;
  final int moments;
  final int verses;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    Widget stat(int value, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$value', style: KharisText.headline.copyWith(color: k.onInk)),
          Text(
            label,
            style: KharisText.caption.copyWith(
              color: k.onInk.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );

    return KInkPanel(
      key: const Key('notes-summary'),
      semanticLabel:
          '$messages messages, $moments moments, $verses verses with notes',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'WHAT YOU’VE NOTED',
              style: KharisText.small.copyWith(color: k.highlightLight),
            ),
            const SizedBox(height: KSpace.md),
            Row(
              children: [
                stat(messages, messages == 1 ? 'message' : 'messages'),
                stat(moments, moments == 1 ? 'moment' : 'moments'),
                stat(verses, verses == 1 ? 'verse' : 'verses'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Messages ──────────────────────────────────────────────────────────────────

class _MessageNotes extends StatelessWidget {
  const _MessageNotes({
    super.key,
    required this.entries,
    required this.onOpen,
    required this.onPlay,
  });

  final List<NotebookEntry> entries;
  final ValueChanged<NotebookEntry> onOpen;
  final Future<void> Function(String key, Duration position) onPlay;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: KSpace.section),
        child: KEmptyState(
          icon: KIcons.soundwave,
          title: 'No message notes yet',
          hint:
              'Open Notes in the player while you listen. Insert pins the '
              'moment, so you can play it again from here.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, entry) in entries.indexed) ...[
          if (i > 0) const SizedBox(height: KSpace.x3),
          _MessageCard(
            key: ValueKey(entry.messageKey),
            entry: entry,
            onOpen: () => onOpen(entry),
            onPlay: (position) => onPlay(entry.messageKey!, position),
          ),
        ],
      ],
    );
  }
}

/// One message: its artwork, title and when last edited, then the moments
/// pinned in it as a timeline, each a time pill that plays from there and
/// what was written. Notes with no moment show as a few lines of text.
/// Swiping it away deletes its notes, after asking.
class _MessageCard extends ConsumerWidget {
  const _MessageCard({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onPlay,
  });

  final NotebookEntry entry;
  final VoidCallback onOpen;
  final ValueChanged<Duration> onPlay;

  /// Moments shown before "and N more".
  static const int _shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final key = entry.messageKey!;
    final message = ref.watch(sermonByIdProvider(key)).valueOrNull;
    final artwork = message?.artworkUrl;
    final moments = [...notepadMoments(entry.notes)]
      ..sort((a, b) => a.position.compareTo(b.position));
    final shown = moments.take(_shown).toList();
    final extra = moments.length - shown.length;

    final card = KCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onOpen,
        borderRadius: const BorderRadius.all(Radius.circular(KRadius.card)),
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  KThumbnail(
                    size: 52,
                    image: artwork == null || artwork.isEmpty
                        ? null
                        : ResizeImage(
                            CachedNetworkImageProvider(artwork),
                            width: 156,
                            height: 156,
                          ),
                  ),
                  const SizedBox(width: KSpace.xl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title ?? message?.title ?? 'Message',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: KharisText.itemTitle.copyWith(color: k.text),
                        ),
                        const SizedBox(height: KSpace.xxs),
                        Text(
                          [
                            if (moments.isNotEmpty)
                              moments.length == 1
                                  ? '1 moment'
                                  : '${moments.length} moments',
                            _editedLabel(entry.updatedAt),
                          ].join(' · '),
                          style: KharisText.caption.copyWith(color: k.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: KSpace.md),
                  KIcon(KIcons.pen, size: KSize.iconSm, color: k.muted),
                ],
              ),
              const SizedBox(height: KSpace.x3),
              if (moments.isEmpty)
                Text(
                  entry.text.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: KharisText.body.copyWith(color: k.muted),
                )
              else
                for (final (i, m) in shown.indexed)
                  _MomentRow(
                    key: Key('notes-moment-$key-$i'),
                    moment: m,
                    last: i == shown.length - 1,
                    onPlay: () => onPlay(m.position),
                  ),
              if (extra > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 84, top: KSpace.xs),
                  child: Text(
                    'and $extra more',
                    style: KharisText.caption.copyWith(color: k.primaryText),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    return Dismissible(
      key: ValueKey('dismiss-$key'),
      direction: DismissDirection.endToStart,
      background: Container(
        decoration: BoxDecoration(
          color: k.error,
          borderRadius: const BorderRadius.all(Radius.circular(KRadius.card)),
        ),
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
        child: Text(
          'Delete',
          style: KharisText.link.copyWith(color: k.onError),
        ),
      ),
      confirmDismiss: (_) => showConfirmSheet(
        context,
        title: 'Delete these notes?',
        message: entry.title == null
            ? 'Everything you wrote on this message will be deleted.'
            : 'Everything you wrote on "${entry.title}" will be deleted.',
        confirmLabel: 'Delete',
      ),
      onDismissed: (_) {
        final repo = ref.read(notesRepositoryProvider);
        for (final note in entry.notes) {
          repo.delete(note.id);
        }
      },
      child: card,
    );
  }
}

/// A moment in the timeline: a time pill that plays from there, a thin
/// line down to the next one, and what was written.
class _MomentRow extends StatelessWidget {
  const _MomentRow({
    super.key,
    required this.moment,
    required this.last,
    required this.onPlay,
  });

  final NotepadMoment moment;
  final bool last;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const radius = BorderRadius.all(Radius.circular(KRadius.chip));
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 72,
            child: Column(
              children: [
                Semantics(
                  button: true,
                  label: 'Play from ${_time(moment.position)}',
                  excludeSemantics: true,
                  child: Material(
                    color: k.primaryTint,
                    borderRadius: radius,
                    child: InkWell(
                      borderRadius: radius,
                      onTap: onPlay,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: KSpace.md,
                          vertical: KSpace.xs,
                        ),
                        // Long times ("1:02:07") shrink to fit the column.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              KIcon(
                                KIcons.play,
                                size: 10,
                                color: k.primaryText,
                              ),
                              const SizedBox(width: KSpace.xs),
                              Text(
                                _time(moment.position),
                                textScaler: TextScaler.noScaling,
                                style: KharisText.small.copyWith(
                                  color: k.primaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: KSpace.xs),
                      color: k.line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                top: KSpace.xxs,
                bottom: last ? 0 : KSpace.xl,
              ),
              child: Text(
                moment.text.isEmpty ? 'Pinned moment' : moment.text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: KharisText.body.copyWith(
                  color: moment.text.isEmpty ? k.muted : k.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Bible ─────────────────────────────────────────────────────────────────────

/// Verse notes grouped by book, books in the order their newest note was
/// written.
class _BibleNotes extends StatelessWidget {
  const _BibleNotes({super.key, required this.notes});

  final List<VerseNote> notes;

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: KSpace.section),
        child: KEmptyState(
          icon: KIcons.bookOpen,
          title: 'No verse notes yet',
          hint: 'Tap a verse in the Bible and choose Add note.',
        ),
      );
    }
    final books = <String, List<VerseNote>>{};
    for (final note in notes) {
      final reference = note.ref.reference;
      final book = reference.substring(0, reference.lastIndexOf(' '));
      (books[book] ??= []).add(note);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, MapEntry(key: book, value: inBook))
            in books.entries.indexed) ...[
          if (i > 0) const SizedBox(height: KSpace.section),
          _BookHeader(book: book, count: inBook.length),
          const SizedBox(height: KSpace.md),
          for (final (j, note) in inBook.indexed) ...[
            if (j > 0) const SizedBox(height: KSpace.md),
            _VerseNoteCard(
              key: ValueKey('verse-note-${note.ref.usfm}'),
              note: note,
            ),
          ],
        ],
      ],
    );
  }
}

/// A book's name and how many of its verses carry notes.
class _BookHeader extends StatelessWidget {
  const _BookHeader({required this.book, required this.count});

  final String book;
  final int count;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Row(
      children: [
        Semantics(
          header: true,
          child: Text(book, style: KharisText.section.copyWith(color: k.text)),
        ),
        const SizedBox(width: KSpace.md),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.md,
            vertical: KSpace.xxs,
          ),
          decoration: BoxDecoration(
            color: k.surface2,
            borderRadius: const BorderRadius.all(Radius.circular(KRadius.chip)),
          ),
          child: Text(
            '$count',
            style: KharisText.small.copyWith(color: k.muted),
          ),
        ),
      ],
    );
  }
}

/// A verse note: the reference and version, the verse with a coloured rule
/// down its side, then the note. Opens the verse in the reader.
class _VerseNoteCard extends StatelessWidget {
  const _VerseNoteCard({super.key, required this.note});

  final VerseNote note;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final verse = note.text.trim();

    return KCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () =>
            context.push(bibleReaderPath(note.ref.location, openVerse: true)),
        borderRadius: const BorderRadius.all(Radius.circular(KRadius.card)),
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${note.ref.reference.toUpperCase()} · '
                      '${note.version}',
                      style: KharisText.small.copyWith(color: k.highlightText),
                    ),
                  ),
                  Text(
                    _editedLabel(note.updatedAt),
                    style: KharisText.caption.copyWith(color: k.muted),
                  ),
                ],
              ),
              if (verse.isNotEmpty) ...[
                const SizedBox(height: KSpace.md),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        width: 3,
                        decoration: BoxDecoration(
                          color: k.highlight,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(width: KSpace.xl),
                      Expanded(
                        child: Text(
                          verse,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: KharisText.reading.copyWith(color: k.text),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: KSpace.x3),
              Container(
                padding: const EdgeInsets.all(KSpace.xl),
                decoration: BoxDecoration(
                  color: k.surface2,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(KRadius.tile),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KIcon(KIcons.pen, size: KSize.iconSm, color: k.muted),
                    const SizedBox(width: KSpace.md),
                    Expanded(
                      child: Text(
                        note.body,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: KharisText.body.copyWith(color: k.text),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
