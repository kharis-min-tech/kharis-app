import 'dart:async';

import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/home/presentation/screens/moments_viewer_screen.dart';
import 'package:kharis_app/features/home/presentation/widgets/home_moments.dart';

/// Runs before every test file. Moments previews forever, so a test that
/// pumps until the tree settles would never finish; the preview has its own
/// test that turns it back on. There is no WebView in tests, so the Moments
/// viewer shows its stills without a YouTube engine. Friends shows its sample
/// people without asking the network whether the friends backend is live.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugMomentsAutoPreview = false;
  // Sample friends, as in a debug build before the friends backend is live,
  // without asking the network whether it is.
  debugFriendsModeOverride = FriendsMode.sample;
  MomentsViewerScreen.debugDisableVideo = true;
  await testMain();
}
