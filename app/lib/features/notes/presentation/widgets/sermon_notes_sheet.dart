import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/friends/presentation/widgets/note_sharing_sheet.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/features/notes/data/notepad.dart';
import 'package:kharis_app/features/notes/presentation/note_anchor.dart';
import 'package:kharis_app/features/notes/presentation/widgets/notepad_editor.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// Binds [SermonNotesSheet] to the engine that owns playback on the screen
/// that opened it.
///
/// Without a binding the sheet reads the audio service: the default, and the
/// only engine reachable outside the unified player. The video mode of the
/// unified player passes one so an inserted timestamp is the VIDEO engine's
/// clock and a timestamp tap seeks the video, instead of waking the stopped
/// audio source underneath it.
class NoteTimelineBinding {
  const NoteTimelineBinding({this.position, this.seek});

  /// Live playback position of the active engine. Null when the engine has no
  /// position channel (the web iframe embed): Insert is then unavailable.
  final Stream<Duration>? position;

  /// Seeks the active engine to a timestamp.
  final Future<void> Function(Duration target)? seek;
}

/// The member's notepad for one message, opened from the player: free typing,
/// with "Insert" stamping the playback moment at the cursor and every stamp
/// tappable to seek back to it.
///
/// Notes are keyed by [NoteTimelineKey], so the audio and video variants of
/// the same message share ONE notepad: a stamp taken at 12:30 in audio seeks
/// to 12:30 in video.
class SermonNotesSheet extends ConsumerWidget {
  const SermonNotesSheet({
    super.key,
    required this.sermon,
    this.timeline,
    this.page = false,
  });

  final Sermon sermon;

  /// Shown as a page of its own (over the player) rather than in a sheet:
  /// the notepad fills what it is given, with no Done row (the page has its
  /// own way back).
  final bool page;

  /// The engine that owns playback where this sheet was opened; null falls
  /// back to the audio service.
  final NoteTimelineBinding? timeline;

  /// How much of the screen height the notepad asks for. The sheet gives it
  /// less when the keyboard or the status bar leave less.
  static const double _heightFactor = 0.7;

  static Future<void> show(
    BuildContext context,
    Sermon sermon, {
    NoteTimelineBinding? timeline,
  }) {
    return showKBottomSheet<void>(
      context: context,
      title: 'Notes',
      builder: (_) => SermonNotesSheet(sermon: sermon, timeline: timeline),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final key = NoteTimelineKey.of(sermon);
    // Wait for the notebook before opening the pad: the notepad is composed
    // once, from everything already written on this message.
    final notebook = ref.watch(notesProvider);
    final loaded = notebook.hasValue || notebook.hasError;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    // The drawing only shows when the notepad keeps room to write under it.
    final roomy =
        MediaQuery.sizeOf(context).height * _heightFactor -
            KNoteTimeline.defaultHeight >
        MediaQuery.textScalerOf(context).scale(260);
    final pad = loaded
        ? NotepadEditor(
            notes: ref.watch(sermonNotesProvider(key)),
            messageKey: key.canonical,
            title: sermon.title,
            timeline: timeline,
            isThisMessage: (playing) =>
                NoteTimelineKey.of(playing).canonical == key.canonical ||
                key.matches(playing.id),
            onSeek: (position) => _seek(context, ref, key, position),
          )
        : const Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(top: KSpace.xl),
              child: KSkeleton(height: KSpace.xxl, radius: KRadius.xs),
            ),
          );
    // The pinned moments, drawn. Folded away while typing, so the keyboard
    // leaves the notepad its room.
    final moments = AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: typing || !loaded || !roomy
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: KSpace.xl),
              child: _Moments(
                sermon: sermon,
                notes: ref.watch(sermonNotesProvider(key)),
                followsAudio: timeline == null,
                onSeek: (position) => _seek(context, ref, key, position),
              ),
            ),
    );
    if (page) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          moments,
          Expanded(child: pad),
        ],
      );
    }

    return Padding(
      // Lift the notepad over the keyboard, so the field, the cursor and
      // Insert stay in view.
      padding: EdgeInsets.only(
        // The keyboard inset can read below zero mid-animation on iOS.
        bottom: math.max(0, MediaQuery.viewInsetsOf(context).bottom),
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * _heightFactor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const KOverline('Notes on'),
                      Text(
                        sermon.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KharisText.itemTitle.copyWith(color: k.text),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: KSpace.md),
                // The notepad, with friends: once there is one.
                if (ref.watch(friendsEnabledProvider))
                  if (ref
                          .watch(sermonNotesProvider(key))
                          .where((n) => n.positionMs == null)
                          .firstOrNull
                      case final notepad?) ...[
                    KTextLink(
                      key: const Key('sermon-notes-share'),
                      label: 'Share',
                      semanticLabel: 'Share these notes with friends',
                      onTap: () => unawaited(
                        showNoteSharingSheet(
                          context,
                          noteId: notepad.id,
                          what: 'your notes on ${sermon.title}',
                        ),
                      ),
                    ),
                    const SizedBox(width: KSpace.x3),
                  ],
                // Closing saves (the notepad flushes as it goes).
                KTextLink(
                  label: 'Done',
                  semanticLabel: 'Done, close notes',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            moments,
            Expanded(child: pad),
          ],
        ),
      ),
    );
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  /// Seeks to a tapped timestamp and keeps the notepad open, so the member
  /// can listen back and keep writing.
  Future<void> _seek(
    BuildContext context,
    WidgetRef ref,
    NoteTimelineKey key,
    Duration position,
  ) async {
    // The opening screen's engine owns playback (video mode of the unified
    // player): seek IT. Waking the audio engine here would double-play
    // underneath the video.
    final engineSeek = timeline?.seek;
    if (engineSeek != null) {
      await engineSeek(position);
      return;
    }

    final result = await NoteAnchor.play(ref, key.canonical, position);
    if (result == NoteAnchorResult.started || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(NoteAnchor.failureMessage(result)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// The message as a soundwave with the member's pinned moments, each note
/// on a post-it at the end of a pencil line. Follows the play head when this
/// message is playing in audio.
class _Moments extends ConsumerWidget {
  const _Moments({
    required this.sermon,
    required this.notes,
    required this.followsAudio,
    required this.onSeek,
  });

  final Sermon sermon;
  final List<Note> notes;
  final bool followsAudio;
  final ValueChanged<Duration> onSeek;

  /// Room after the last moment when the message's length is unknown.
  static const double _tail = 1.25;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moments = notepadMoments(notes);
    final playing = ref.watch(currentSermonProvider);
    final isThis =
        followsAudio &&
        playing != null &&
        NoteTimelineKey.of(playing).canonical ==
            NoteTimelineKey.of(sermon).canonical;
    final position = isThis ? ref.watch(positionProvider).valueOrNull : null;
    final playingLength = isThis
        ? ref.watch(durationProvider).valueOrNull
        : null;
    final latest = moments.fold<Duration>(
      Duration.zero,
      (a, m) => m.position > a ? m.position : a,
    );
    final length =
        sermon.duration ??
        playingLength ??
        (latest > Duration.zero ? latest * _tail : const Duration(minutes: 40));

    return KNoteTimeline(
      key: const Key('notes-timeline'),
      moments: [
        for (final m in moments) KNoteMoment(at: m.position, text: m.text),
      ],
      length: length,
      position: position,
      seed: sermon.id.hashCode,
      emptyHint: 'Tap Insert while you listen to pin a moment here.',
      onSeek: onSeek,
    );
  }
}
