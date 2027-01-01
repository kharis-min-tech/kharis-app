import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';

/// Backend Cloud Functions configuration.
///
/// Every `getX` endpoint lives in ONE Firebase project. Keep that project name
/// here rather than repeating the host in each repository — commit e91366f
/// re-pointed the app's Firebase SDK at a different project while these URLs
/// stayed behind, which split the data layer in two: HTTP reads came from one
/// project while Firestore reads, auth and FCM came from another. The symptom
/// was content appearing briefly (API) and then being replaced by empty or
/// stale data (Firestore), plus push notifications that could never arrive.
abstract final class ApiConfig {
  /// Firebase project that hosts the Cloud Functions and Firestore data.
  static const String backendProjectId = 'kharis-app-47c49';

  static const String region = 'us-central1';

  static const String _base =
      'https://$region-$backendProjectId.cloudfunctions.net';

  /// The Kharis API (github.com/kharis-min-tech/Kharis-app-backend), a
  /// Cloudflare Worker in front of the Content Studio's database. Branches
  /// are read from it (`GET {apiBaseUrl}/api/branches`).
  static const String apiBaseUrl =
      'https://kharis-app-backend.itadmin-a94.workers.dev';

  /// Kharis Content Studio (https://kharis-content.itadmin-a94.workers.dev)
  /// data the API does not serve yet: services, venues, events,
  /// announcements, the live stream and the daily reading, prayer and
  /// message, read over Supabase REST (`{supabaseUrl}/rest/v1/{table}`).
  static const String supabaseUrl = 'https://cqgyiqxhpxwasogpdghx.supabase.co';

  /// Supabase publishable (anon) key. Public by design: it ships in the
  /// Studio's own web bundle and row-level security only grants reads of
  /// published content.
  static const String supabasePublishableKey =
      'sb_publishable_fT5_NGYsk0Uh4IO_uYfXvg_ZhR8bl7K';

  /// The public sermon API (yetanothersermon.host), called directly on
  /// mobile with a browser User-Agent.
  static const String sermonApiDirectBase =
      'https://yetanothersermon.host/_/kc/public-api/v1/';

  /// Same API through the `sermonApiProxy` Cloud Function. The upstream host
  /// sends no CORS headers, so browsers cannot call it directly; the proxy
  /// adds them and rewrites `next` links to stay on the proxy.
  static const String sermonApiProxyBase = '$_base/sermonApiProxy/';

  /// Base URL for sermon API reads on this platform.
  static const String sermonApiBase = kIsWeb
      ? sermonApiProxyBase
      : sermonApiDirectBase;

  /// True when the Firebase SDK is configured against a different project than
  /// the one serving the HTTP API. In that state Firestore, Auth and FCM all
  /// talk to a project that holds none of the content, and FCM topics resolve
  /// in the wrong namespace so pushes are silently undeliverable.
  static bool get isProjectSplit =>
      DefaultFirebaseOptions.currentPlatform.projectId != backendProjectId;

  /// Logs a prominent startup banner when the SDK project and the API project
  /// disagree.
  ///
  /// Deliberately does NOT throw: the original failure mode was silence, not
  /// insufficient severity, and asserting here would abort startup before
  /// `runApp` and brick the app for anyone doing unrelated UI work.
  static void warnIfProjectSplit() {
    if (!isProjectSplit) return;
    final sdk = DefaultFirebaseOptions.currentPlatform.projectId;
    debugPrint(
      '\n'
      '========================= FIREBASE PROJECT SPLIT =========================\n'
      ' Firebase SDK project : $sdk\n'
      ' Cloud Functions API  : $backendProjectId\n'
      '\n'
      ' Firestore, Auth and FCM are talking to "$sdk", which holds none of the\n'
      ' content the API returns. Expect content to appear then vanish, admin\n'
      ' writes to go missing, and push notifications never to arrive.\n'
      '\n'
      ' Fix: run `flutterfire configure --project=$backendProjectId` in app/\n'
      '==========================================================================\n',
    );
  }
}

class AppConstants {
  static const String deviceTokenAdded = "deviceTokenAdded";
  static const String isUserFirstTime = "isUserFirstTime";
  static const String userObject = "userObject";
  static const String userToken = "userToken";
  static const String verificationToken = "verificationToken";
  static const String cloudinaryUrl = "dll2cpmyv";

  static const String identifier = "userIdentifier";

  /// Legacy: older builds kept the password here in plain text. Only read
  /// to delete it.
  static const String userPassword = "userPassword";
}

class AppURL {
  /// `--dart-define=KHARIS_API_URL=http://127.0.0.1:8787/api/` points the app
  /// at a local copy of the backend.
  static const String baseUrl = String.fromEnvironment(
    'KHARIS_API_URL',
    defaultValue: "https://kharis-app-backend.itadmin-a94.workers.dev/api/",
  );

  /// YouVersion's versions, in its own JSON. The server holds the key and one
  /// saved copy of each reply for every member.
  static const String youVersion = "bible/youversion";
  static const String registerUser = "auth/register";
  static const String loginUser = "auth/login";
  static const String logoutUser = "auth/logout";
  static const String forgotPassword = "auth/forgot-password";
  static const String resetPassword = "auth/reset-password";
  static const String verifyEmail = "auth/verify-email";
  static const String resendVerification = "auth/resend-verification";

  /// Profile photo upload: `POST` multipart form data with the image as
  /// `file` (JPEG, PNG, GIF or WebP, up to 5 MB); answers
  /// `{status, message, data: {url}}`. Save the URL with `PATCH users/me`
  /// as `imageUrl`.
  static const String profileImage = "users/me/profile-image";
  static const String user = "users/me";
  static const String deviceToken = "users/devices";

  /// `DELETE users/devices/{id}`, with an id from `GET users/devices`.
  static String device(String id) => "users/devices/${Uri.encodeComponent(id)}";

  /// The signed-in member's inbox (`GET`).
  static const String notifications = "notification";

  /// `PATCH notification/{id}/read`.
  static String notificationRead(String id) =>
      "notification/${Uri.encodeComponent(id)}/read";
}
