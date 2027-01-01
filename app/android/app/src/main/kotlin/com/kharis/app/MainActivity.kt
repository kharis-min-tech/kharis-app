package com.kharis.church

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.MediaButtonLink
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Host activity.
 *
 * Extends [AudioServiceActivity] because audio_service requires it for the
 * notification / lock-screen media controls, and creates the FCM default
 * notification channel named by `default_notification_channel_id` in the
 * manifest. Firebase never creates that channel itself, and on API 26+ the
 * system silently drops notifications posted to a channel that doesn't exist.
 *
 * Also answers `openNotificationSettings` on [SYSTEM_SETTINGS_CHANNEL]: once a
 * member has refused notifications for good, Android no longer shows its
 * prompt and only the system settings page can turn them back on.
 *
 * And holds a Wi-Fi lock on [PLAYBACK_LOCKS_CHANNEL] while a message streams
 * (`PlaybackNetworkLock` in Dart). ExoPlayer takes one only when asked
 * (`setWakeMode(WAKE_MODE_NETWORK)`) and just_audio never asks, so with the
 * screen locked Wi-Fi could go to power save mid-message and the stream ran
 * dry. The handler stays registered when the activity goes: audio_service
 * keeps the engine (and playback) running without it, and the lock must
 * still be releasable then.
 *
 * And reconnects the media buttons on [MEDIA_BUTTONS_CHANNEL] (see
 * [MediaButtonLink]); that handler stays registered for the same reason.
 */
class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createDefaultNotificationChannel()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_SETTINGS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openNotificationSettings" -> result.success(openNotificationSettings())
                    else -> result.notImplemented()
                }
            }
        registerMediaButtons(flutterEngine)
        val appContext = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLAYBACK_LOCKS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setWifiLock" -> {
                        setWifiLock(appContext, call.argument<Boolean>("held") == true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun registerMediaButtons(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_BUTTONS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "restore" -> result.success(MediaButtonLink.restore())
                    else -> result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // The engine is cached by audio_service and outlives this activity.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_SETTINGS_CHANNEL)
            .setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun openNotificationSettings(): Boolean {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            )
        }
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    private fun createDefaultNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            getString(R.string.default_notification_channel_id),
            getString(R.string.default_notification_channel_name),
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = getString(R.string.default_notification_channel_description)
        }
        getSystemService(NotificationManager::class.java)
            ?.createNotificationChannel(channel)
    }

    private companion object {
        const val SYSTEM_SETTINGS_CHANNEL = "com.kharis.church/system_settings"
        const val MEDIA_BUTTONS_CHANNEL = "com.kharis.church/media_buttons"
        const val PLAYBACK_LOCKS_CHANNEL = "com.kharis.church/playback_locks"

        /** One lock for the process, shared by every activity instance. */
        private var wifiLock: WifiManager.WifiLock? = null

        /** What ExoPlayer's own WAKE_MODE_NETWORK takes. */
        @Suppress("DEPRECATION")
        fun setWifiLock(context: Context, held: Boolean) {
            val lock = wifiLock ?: (context.getSystemService(Context.WIFI_SERVICE) as? WifiManager)
                ?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "kharis:playback")
                ?.apply { setReferenceCounted(false) }
                ?.also { wifiLock = it }
                ?: return
            if (held && !lock.isHeld) lock.acquire()
            if (!held && lock.isHeld) lock.release()
        }
    }
}
