package com.example.tams_mobile

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createPushChannel()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SOUND_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "play") {
                    playNotificationSound()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    /**
     * The channel FCM posts pushes to while the app is in the background
     * (the default_notification_channel_id in AndroidManifest.xml). High
     * importance: the notification pops up on screen and plays the phone's
     * notification sound, so an approval request isn't missed (PRD 10.2).
     * Without it FCM falls back to "Miscellaneous", which doesn't pop up.
     */
    private fun createPushChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            PUSH_CHANNEL_ID,
            "Approvals and alerts",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Borrow requests waiting for your approval, and " +
                "warnings about loans you approved"
        }
        getSystemService(NotificationManager::class.java)
            .createNotificationChannel(channel)
    }

    /** For pushes that arrive while the app is open: the OS plays nothing. */
    private fun playNotificationSound() {
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val ringtone = RingtoneManager.getRingtone(applicationContext, uri) ?: return
        // As a notification, so silent mode and Do Not Disturb mute it.
        ringtone.audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        ringtone.play()
    }

    companion object {
        private const val PUSH_CHANNEL_ID = "high_importance_channel"
        private const val SOUND_CHANNEL = "tams/notification_sound"
    }
}
