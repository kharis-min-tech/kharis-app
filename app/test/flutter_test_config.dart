import 'dart:async';

import 'package:kharis_app/features/home/presentation/screens/moments_viewer_screen.dart';
import 'package:kharis_app/features/home/presentation/widgets/home_moments.dart';

/// Runs before every test file. Moments previews forever, so a test that
/// pumps until the tree settles would never finish; the preview has its own
/// test that turns it back on. There is no WebView in tests, so the Moments
/// viewer shows its stills without a YouTube engine.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugMomentsAutoPreview = false;
  MomentsViewerScreen.debugDisableVideo = true;
  await testMain();
}
