package com.example.nokkam

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build

/** Posts usage alerts with the framework NotificationManager. */
object UsageNotifier {
    private const val CHANNEL_ID = "usage_alerts"

    /** False when the user turned notifications off, or denied the Android 13 permission. */
    fun canNotify(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return false
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.N || nm.areNotificationsEnabled()
    }

    fun post(context: Context, alert: Alert, source: UsageSource) {
        val (id, title, body) = when (alert) {
            is Alert.Continuous -> Triple(
                1000 + (alert.pkg.hashCode() and 0xFFF),
                "Time for a break?",
                "You've been using ${source.label(alert.pkg)} for about " +
                    "${alert.runMs / 60_000} min without a break. " +
                    "Android reports usage with a delay, so this may be a little late.",
            )
            is Alert.Goal -> {
                val daily = alert.key == TOTAL_GOAL_KEY
                Triple(
                    if (daily) 2000 else 3000 + (alert.key.hashCode() and 0xFFF),
                    if (daily) "Daily screen-time target reached"
                    else "${source.label(alert.key)} target reached",
                    "${alert.usedMs / 60_000} min used today. Your target is " +
                        "${alert.targetMs / 60_000} min.",
                )
            }
        }
        ensureChannel(context)
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_nokkam)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(id, notification)
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Usage alerts", NotificationManager.IMPORTANCE_DEFAULT)
                .apply { description = "Break reminders and screen-time target alerts." }
        )
    }
}
