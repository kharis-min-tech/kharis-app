import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/notes/presentation/widgets/sermon_notes_sheet.dart';
import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/presentation/widgets/download_button.dart';
import 'package:kharis_app/features/playlists/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/downloads_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The menu of a message in a list, from its ⋯: Play next, Add to queue, Add
/// to collection, Download and My notes. A message with no audio recording
/// can't be queued or downloaded, so it has only the other two.
///
/// [context] is the row's: the menu closes before a choice runs, so what it
/// opens or says belongs to the page underneath.
Future<void> showMessageMenu(BuildContext context, Sermon sermon) =>
    showKBottomSheet<void>(
      context: context,
      title: sermon.title,
      builder: (_) => _MessageMenu(sermon: sermon, page: context),
    );

class _MessageMenu extends ConsumerWidget {
  const _MessageMenu({required this.sermon, required this.page});

  final Sermon sermon;
  final BuildContext page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messenger = ScaffoldMessenger.maybeOf(page);
    VoidCallback closeThen(void Function() action) => () {
      Navigator.of(context).pop();
      action();
    };

    return KListGroup(
      children: [
        if (sermon.hasAudio) ...[
          KListRow(
            key: const Key('sheet-play-next'),
            title: 'Play next',
            leading: const KIconTile(KIcons.playCircle),
            onTap: closeThen(() {
              final audio = ref.read(audioPlayerServiceProvider);
              unawaited(_queue(audio, messenger, next: true));
            }),
          ),
          KListRow(
            key: const Key('sheet-add-to-queue'),
            title: 'Add to queue',
            leading: const KIconTile(KIcons.sort),
            onTap: closeThen(() {
              final audio = ref.read(audioPlayerServiceProvider);
              unawaited(_queue(audio, messenger, next: false));
            }),
          ),
        ],
        KListRow(
          key: const Key('sheet-add-to-collection'),
          title: 'Add to collection',
          leading: const KIconTile(KIcons.collection),
          showChevron: true,
          onTap: closeThen(() {
            if (!page.mounted) return;
            unawaited(
              showAddToPlaylistSheet(
                page,
                sermonId: sermon.id,
                sermonTitle: sermon.title,
              ),
            );
          }),
        ),
        if (sermon.hasAudio) _download(ref, messenger, closeThen),
        KListRow(
          key: const Key('sheet-open-notes'),
          title: 'My notes',
          leading: const KIconTile(KIcons.note),
          showChevron: true,
          onTap: closeThen(() {
            if (page.mounted) unawaited(SermonNotesSheet.show(page, sermon));
          }),
        ),
      ],
    );
  }

  Widget _download(
    WidgetRef ref,
    ScaffoldMessengerState? messenger,
    VoidCallback Function(void Function() action) closeThen,
  ) {
    final repository = ref.read(downloadsRepositoryProvider);
    final status = ref.watch(downloadStatusProvider(sermon.id));
    void say(String text) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    return switch (status) {
      Downloading(:final fraction) => KListRow(
        key: const Key('sheet-download'),
        title: 'Cancel download',
        meta: fraction == null
            ? 'Downloading'
            : '${(fraction * 100).round()}% downloaded',
        leading: const KIconTile(KIcons.close),
        onTap: closeThen(() => repository.cancel(sermon.id)),
      ),
      Downloaded() => KListRow(
        key: const Key('sheet-download'),
        title: 'Remove download',
        meta: 'On this phone',
        leading: const KIconTile(KIcons.check),
        onTap: closeThen(() {
          unawaited(repository.delete(sermon.id));
          say('Download removed');
        }),
      ),
      NotDownloaded() || DownloadFailed() => KListRow(
        key: const Key('sheet-download'),
        title: 'Download',
        leading: const KIconTile(KIcons.download),
        onTap: closeThen(() {
          say('Downloading');
          unawaited(
            repository.download(sermon).then((result) {
              if (result is! DownloadFailed) return;
              repository.clearFailure(sermon.id);
              say(DownloadButton.failureMessage(result.reason));
            }),
          );
        }),
      ),
    };
  }

  /// Play next ([next]) or Add to queue, then says what happened, with Undo.
  /// With nothing playing the message is made ready in the mini player
  /// instead.
  Future<void> _queue(
    AudioPlayerService audio,
    ScaffoldMessengerState? messenger, {
    required bool next,
  }) async {
    final before = audio.queue;
    final added = next
        ? await audio.playNext(sermon)
        : await audio.addToQueue(sermon);
    if (!added) return;
    KHaptics.tap();
    // Playing now, or queued already: nothing to undo.
    final changed = before != null && audio.queue != before;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            before == null
                ? 'Ready to play in the player'
                : before.current.id == sermon.id
                ? 'Playing now'
                : !changed
                ? 'Already in your queue'
                : next
                ? 'Playing next'
                : 'Added to your queue',
          ),
          persist: false,
          action: changed
              ? SnackBarAction(
                  label: 'Undo',
                  onPressed: () => unawaited(audio.undoAdd(sermon, before)),
                )
              : null,
        ),
      );
  }
}
