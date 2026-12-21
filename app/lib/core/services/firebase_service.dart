import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../../firebase_options.dart';

/// Toggle this to `true` once you've run `flutterfire configure`.
/// When `false` the app runs entirely on mock / local data.
const bool kUseFirebase = true;

class FirebaseService {
  FirebaseService._();

  /// Initialises the Firebase app using FlutterFire CLI generated options.
  /// Run `flutterfire configure` first to generate `lib/firebase_options.dart`.
  static Future<void> init() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  //   Future<void> firebasePushNotification() async {
  //   FirebaseNotificationManager notificationManager =
  //       FirebaseNotificationManager();
  //   await notificationManager.registerNotification();
  //   try {
  //     await notificationManager.deviceToken;
  //     String? token = await notificationManager.deviceToken;
  //     debugPrint("Device Token => $token");
  //   } catch (ex) {
  //     debugPrint(ex.toString());
  //   }
  // }
}
