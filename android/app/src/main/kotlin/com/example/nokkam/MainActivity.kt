package com.example.nokkam

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The single usage channel. Everything runs on demand when Dart asks, or from
 * one inexact alarm (see [UsageMonitor]). There is no service and no polling.
 *
 * Extends FragmentActivity (through FlutterFragmentActivity), which the
 * `health` plugin needs to show the Health Connect permission sheet.
 */
class MainActivity : FlutterFragmentActivity() {
    private var pendingNotificationResult: MethodChannel.Result? = null

    /**
     * Health Connect opens the app with VIEW_PERMISSION_USAGE when the user taps
     * NOKKAM in its permission screen. Start on the in-app privacy page then.
     */
    override fun getInitialRoute(): String? =
        if (intent?.action in HEALTH_PRIVACY_ACTIONS) {
            HEALTH_PRIVACY_ROUTE
        } else {
            super.getInitialRoute()
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HEALTH_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openHealthConnectSettings" -> openHealthConnectSettings(result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(UsageSource(this).hasAccess())
                    "openSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }
                    "getUsageDays" -> getUsageDays(call, result)
                    "syncConfig" -> {
                        val map = call.arguments as? Map<*, *>
                        if (map == null) {
                            result.error("BAD_ARGS", "Expected a map", null)
                        } else {
                            UsageConfigStore(this).saveConfig(map)
                            UsageMonitor.onConfigChanged(this)
                            result.success(null)
                        }
                    }
                    "monitorStatus" -> {
                        val store = UsageConfigStore(this)
                        result.success(
                            mapOf(
                                "status" to store.lastStatus,
                                "lastCheckAt" to store.lastCheckAt.takeIf { it > 0 },
                            )
                        )
                    }
                    "notificationAccess" -> result.success(notificationAccess())
                    "requestNotificationPermission" -> requestNotificationPermission(result)
                    "openNotificationSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Arguments: ranges (list of [startMs, endMs]), minBreakMs, runThresholdMs,
     * crossCheckLast. Returns one map per range with the apps' foreground time,
     * approximate opens, screen-interactive time, long continuous runs, and
     * optionally Android's aggregate total as a cross-check.
     */
    private fun getUsageDays(call: MethodCall, result: MethodChannel.Result) {
        val source = UsageSource(this)
        if (!source.hasAccess()) {
            result.error("NO_PERMISSION", "Usage access not granted", null)
            return
        }
        val ranges = (call.argument<List<List<Number>>>("ranges") ?: emptyList())
            .map { it[0].toLong() to it[1].toLong() }
        if (ranges.isEmpty()) {
            result.success(emptyList<Any>())
            return
        }
        val minBreakMs = call.argument<Number>("minBreakMs")?.toLong() ?: 120_000L
        val runThresholdMs = call.argument<Number>("runThresholdMs")?.toLong() ?: 900_000L
        val crossCheckLast = call.argument<Boolean>("crossCheckLast") ?: false

        Thread {
            try {
                val now = System.currentTimeMillis()
                val from = ranges.minOf { it.first } - UsageSource.LOOKBACK_MS
                val excluded = source.excludedPackages()
                val events = source.events(from, now)
                val intervals = UsageLogic.fold(events, now, excluded)

                val days = ranges.mapIndexed { index, (start, rawEnd) ->
                    val end = minOf(rawEnd, now)
                    val totals = UsageLogic.totalsByPackage(intervals, start, end)
                    val opens = UsageLogic.opensByPackage(intervals, start, end)
                    val apps = totals.entries
                        .sortedByDescending { it.value }
                        .map {
                            mapOf(
                                "pkg" to it.key,
                                "label" to source.label(it.key),
                                "ms" to it.value,
                                "opens" to (opens[it.key] ?: 0),
                            )
                        }
                    val runs = UsageLogic
                        .runs(UsageLogic.clip(intervals, start, end), minBreakMs)
                        .filter { it.duration >= runThresholdMs }
                        .map {
                            mapOf(
                                "pkg" to it.pkg,
                                "label" to source.label(it.pkg),
                                "startMs" to it.start,
                                "endMs" to it.end,
                                "ongoing" to it.ongoing,
                            )
                        }
                    val cross = if (crossCheckLast && index == ranges.lastIndex) {
                        source.aggregateForegroundMs(start, end, excluded)
                    } else null
                    mapOf(
                        "startMs" to start,
                        "endMs" to end,
                        "apps" to apps,
                        "screenMs" to UsageLogic.screenInteractiveMs(events, start, end),
                        "runs" to runs,
                        "aggregateMs" to cross,
                    )
                }
                runOnUiThread { result.success(days) }
            } catch (e: Exception) {
                runOnUiThread { result.error("QUERY_FAILED", e.message, null) }
            }
        }.start()
    }

    /**
     * Opens Health Connect's own screen, where the user manages which apps can
     * read their data. Tries the platform screen first, then the Jetpack one.
     */
    private fun openHealthConnectSettings(result: MethodChannel.Result) {
        val candidates = listOf(
            "android.health.connect.action.HEALTH_CONNECT_SETTINGS",
            "androidx.health.ACTION_HEALTH_CONNECT_SETTINGS",
        )
        for (action in candidates) {
            try {
                startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(null)
                return
            } catch (_: ActivityNotFoundException) {
                // Try the next screen name.
            }
        }
        result.error("UNAVAILABLE", "Health Connect settings are not available", null)
    }

    /** "granted", "denied" (can still ask) or "blocked" (must use system settings). */
    private fun notificationAccess(): String {
        if (UsageNotifier.canNotify(this)) return "granted"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED &&
            !hasAskedBefore()
        ) return "denied"
        return "blocked"
    }

    private fun hasAskedBefore(): Boolean =
        getSharedPreferences("usage_monitor", MODE_PRIVATE).getBoolean("asked_notif", false)

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (UsageNotifier.canNotify(this)) {
            result.success("granted")
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            // Below Android 13 only the system settings switch exists.
            result.success("blocked")
            return
        }
        if (pendingNotificationResult != null) {
            result.error("BUSY", "A permission request is already open", null)
            return
        }
        pendingNotificationResult = result
        getSharedPreferences("usage_monitor", MODE_PRIVATE)
            .edit().putBoolean("asked_notif", true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_NOTIFICATIONS) return
        val result = pendingNotificationResult ?: return
        pendingNotificationResult = null
        result.success(notificationAccess())
    }

    companion object {
        private const val CHANNEL = "com.example.nokkam/usage_stats"
        private const val HEALTH_CHANNEL = "com.example.nokkam/health"
        private const val HEALTH_PRIVACY_ROUTE = "/health-privacy"
        private const val VIEW_PERMISSION_USAGE = "android.intent.action.VIEW_PERMISSION_USAGE"
        private const val SHOW_PERMISSIONS_RATIONALE = "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"
        private val HEALTH_PRIVACY_ACTIONS = setOf(VIEW_PERMISSION_USAGE, SHOW_PERMISSIONS_RATIONALE)
        private const val REQUEST_NOTIFICATIONS = 4101
    }
}
