import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/player/presentation/widgets/player_top_bar.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'media_player_screen.dart';

/// Full-screen Now Playing, reached from the mini player at `/player`.
///
/// A thin shell over [MediaPlayerScreen]: it captures the currently loaded
/// sermon once and hands it to the unified player in audio mode, so the mini
/// player and every list tap land on the same screen, same toggle, same
/// transport controls.
class FullPlayerScreen extends ConsumerStatefulWidget {
  const FullPlayerScreen({super.key, this.simple = false});

  /// See [MediaPlayerScreen.simple].
  final bool simple;

  @override
  ConsumerState<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

class _FullPlayerScreenState extends ConsumerState<FullPlayerScreen> {
  /// Captured once: this screen presents the message that was loaded when it
  /// opened. Watching the provider instead would tear the player down the
  /// moment a switch to video stops the audio source and clears the current
  /// sermon.
  Sermon? _sermon;

  @override
  void initState() {
    super.initState();
    _sermon = ref.read(currentSermonProvider);
  }

  @override
  Widget build(BuildContext context) {
    final sermon = _sermon;
    if (sermon == null) return const _NothingPlaying();
    return MediaPlayerScreen(
      key: ValueKey('full-player-${sermon.id}'),
      sermon: sermon,
      mode: MediaMode.audio,
      simple: widget.simple,
      // No queue: Previous / Next keep walking the audio engine's.
    );
  }
}

/// Reached only when `/player` opens with nothing loaded (e.g. a deep link):
/// the mini player never navigates here without a sermon.
class _NothingPlaying extends StatelessWidget {
  const _NothingPlaying();

  @override
  Widget build(BuildContext context) {
    // Deep-linked here with nothing beneath: go home rather than pop into an
    // empty stack.
    void close() => Navigator.of(context).canPop()
        ? Navigator.of(context).pop()
        : context.go('/home');

    return Scaffold(
      backgroundColor: context.k.bg,
      body: SafeArea(
        child: Column(
          children: [
            PlayerTopBar(onClose: close),
            Expanded(
              child: Center(
                child: KEmptyState(
                  icon: KIcons.soundwave,
                  title: 'Nothing playing yet',
                  hint: 'Choose a message to start listening.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
