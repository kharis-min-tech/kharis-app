import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:kharis_app/features/friends/providers/friends_notes.dart';
import 'package:kharis_app/features/friends/providers/friends_sync.dart';
import 'package:kharis_app/features/friends/providers/nudges_providers.dart';
import 'package:kharis_app/shared/widgets/reduce_motion_scope.dart';
import 'package:kharis_app/core/configs/app_startup.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

import 'core/services/app_router.dart';
import 'features/shared_links/presentation/open_in_app_banner.dart';
import 'core/constants/api_config.dart';
import 'core/services/cache_service.dart';
import 'core/services/notification_service.dart';
import 'shared/providers/theme_provider.dart';
import 'theme/kharis_theme.dart';
import 'ui/components/k_layout.dart';
import 'shared/providers/audio_provider.dart';
import 'features/player/data/first_hints.dart';
import 'features/player/data/kharis_audio_handler.dart';
import 'shared/providers/cache_provider.dart';
import 'shared/providers/event_reminders_provider.dart';
import 'shared/providers/sermon_provider.dart';
import 'shared/providers/notification_provider.dart';
import 'shared/providers/onboarding_provider.dart';
import 'shared/providers/sound_focus_provider.dart';
import 'shared/providers/text_size_provider.dart';

Future<void> main() async {
  // Catch all errors in release mode
  runZonedGuarded(
    () async {
      final binding = WidgetsFlutterBinding.ensureInitialized();
      FlutterNativeSplash.preserve(widgetsBinding: binding);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      // Real paths on web (no `#/`), so a shared link such as
      // https://<AppLinks.host>/m/<id> routes in the web app exactly as it
      // does in the native apps. No-op off the web.
      usePathUrlStrategy();
      // Plus Jakarta Sans is bundled (assets/fonts), so first launch renders
      // the same offline as online. Its SIL Open Font License appears in the
      // licences page.
      LicenseRegistry.addLicense(() async* {
        yield LicenseEntryWithLineBreaks([
          'PlusJakartaSans',
        ], await rootBundle.loadString('assets/fonts/OFL.txt'));
        yield LicenseEntryWithLineBreaks([
          'Lucide',
        ], await rootBundle.loadString('assets/icons/lucide/LICENSE.txt'));
      });

      // Lock-screen / notification / CarPlay media controls (Now Playing):
      // skip back 15 s, play/pause, skip forward 30 s, and Previous / Next
      // message when the queue has them (see KharisAudioHandler). Registered
      // once, before any AudioPlayer is created.
      final audioHandler = await KharisAudioHandler.init();
      FlutterError.onError = (details) {
        if (kDebugMode) {
          FlutterError.dumpErrorToConsole(details);
        }
      };

      // Loudly surface a Firebase SDK vs Cloud Functions project mismatch —
      // that silently splits Firestore/Auth/FCM away from the API's content.
      ApiConfig.warnIfProjectSplit();
      // Run independent startup work concurrently so first paint isn't blocked
      // by prefs + Hive + Firebase in series.
      final results = await Future.wait([
        SharedPreferences.getInstance(),
        CacheService.init(),
        AppStartUp().setUp(),
      ]);
      // Pass all uncaught "fatal" errors from the framework to Crashlytics
      final prefs = results[0] as SharedPreferences;
      final cacheService = results[1] as CacheService;
      FlutterError.onError = (errorDetails) {
        FirebaseCrashlytics.instance.recordFlutterFatalError(errorDetails);
      };
      // Pass all uncaught asynchronous errors that aren't handled by the Flutter framework to Crashlytics
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
      // The OS media controls fail natively and out of sight: a Now Playing
      // update the platform rejects leaves the message playing with no
      // notification and no foreground service (Android then freezes the
      // app). audio_service hands those failures here; report them.
      AudioService.asyncError.listen((error) {
        FirebaseCrashlytics.instance.recordError(
          error,
          null,
          reason: 'audio_service rejected a Now Playing update',
        );
      });
      runApp(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            audioHandlerProvider.overrideWithValue(audioHandler),
            cacheServiceProvider.overrideWithValue(cacheService),
            sermonArchiveCacheProvider.overrideWithValue(cacheService),
          ],
          child: const KharisApp(),
        ),
      );
      // Keep the branded splash up until the first themed frame paints, so
      // there's no white gap between the native splash and the app content.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => FlutterNativeSplash.remove(),
      );
    },
    (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    },
  );
}

/// Bounds for the member's system text size: up to 200% (the spec's
/// accessibility floor); below 0.85x text is no longer legible.
const double kMinTextScale = 0.85;
const double kMaxTextScale = 2.0;

/// `MaterialApp.builder` that honours the system text size, multiplied by the
/// member's Text size choice ([factor]), within
/// [kMinTextScale]..[kMaxTextScale] for every route, dialog and sheet.
Widget clampTextScaling(
  BuildContext context,
  Widget? child, {
  double factor = 1.0,
}) {
  final media = MediaQuery.of(context);
  final scale = (media.textScaler.scale(1) * factor).clamp(
    kMinTextScale,
    kMaxTextScale,
  );
  return MediaQuery(
    data: media.copyWith(textScaler: TextScaler.linear(scale)),
    child: child ?? const SizedBox.shrink(),
  );
}

/// The app's theme for [brightness]: purely [KharisTheme].
ThemeData kharisAppTheme(Brightness brightness) =>
    brightness == Brightness.dark ? KharisTheme.dark() : KharisTheme.light();

/// `MaterialApp.builder` step that keeps the status bar and the system
/// navigation bar in step with the active theme.
Widget themedSystemUi(BuildContext context, Widget child) {
  final k = context.k;
  final dark = context.isDarkTheme;
  final icons = dark ? Brightness.light : Brightness.dark;
  return AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarColor: kClear(k.bg),
      statusBarIconBrightness: icons,
      // iOS: the brightness of the bar itself, so its text contrasts.
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: k.bg,
      systemNavigationBarDividerColor: kClear(k.bg),
      systemNavigationBarIconBrightness: icons,
    ),
    child: child,
  );
}

class KharisApp extends ConsumerWidget {
  const KharisApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // FCM setup (permission prompt, token, handlers) runs off the first frame:
    // this only kicks off the future, the widget tree never awaits it.
    ref.watch(notificationInitProvider);
    // A 401 on a signed-in request ends the session: go to sign-in.
    ref.watch(sessionExpiryRedirectProvider);
    // Keeps preference-gated topic subscriptions in step with saved prefs.
    ref.watch(notificationTopicSyncProvider);
    // Re-arms weekly event reminders and opens the event when a reminder
    // tap started the app.
    ref.watch(eventReminderStartupProvider);
    // The member's Text size choice, applied on top of the system text size.
    final textSizeFactor = ref.watch(textSizeFactorProvider);
    // One sound at a time: message audio yields to any other player.
    ref.watch(audioSoundFocusProvider);
    // Continue listening / History pick up artwork added after a play.
    ref.watch(playbackSnapshotRefreshProvider);
    // The few hints a new listener gets, at the moment each is useful.
    ref.watch(firstHintMomentsProvider);
    // Friends: the member is here (and in which time zone), and their plan
    // progress, while the friends backend is live.
    ref.watch(friendsSyncProvider);
    // Notes on the member's account, and what they did today for nudges.
    ref.watch(noteServerSyncProvider);
    ref.watch(nudgeActivityProvider);
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (BuildContext context, child) => MaterialApp.router(
        debugShowCheckedModeBanner: false,
        title: 'Kharis Church',
        themeMode: ref.watch(themeModeProvider),
        theme: kharisAppTheme(Brightness.light),
        darkTheme: kharisAppTheme(Brightness.dark),
        scaffoldMessengerKey: kharisMessengerKey,
        routerConfig: ref.watch(appRouterProvider),
        // On web, a shared link opened in the browser gets the "Open in the
        // Kharis app" bar above every route.
        // iOS Reduce Motion reaches every reduced-motion check, as Android's
        // Remove animations already does.
        builder: (context, child) => ReduceMotionScope(
          child: themedSystemUi(
            context,
            clampTextScaling(
              context,
              OpenInAppBanner(child: child ?? const SizedBox.shrink()),
              factor: textSizeFactor,
            ),
          ),
        ),
      ),
    );
  }
}
