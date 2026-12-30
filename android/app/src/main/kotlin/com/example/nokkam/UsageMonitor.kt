package com.example.nokkam

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.SystemClock

/**
 * Break and goal alerts without polling and without a foreground service.
 *
 * One inexact, non-waking alarm is armed at a time. When it fires we read
 * the usage events once, notify if something is due, then arm the next alarm:
 *  - while an app has been open for a while: when it would reach the threshold,
 *  - otherwise: an idle check every [IDLE_MS].
 * Non-waking alarms never wake a sleeping phone, and Android may defer them in
 * Doze or batch them, so alerts can be late. That is expected and documented
 * in the app.
 *
 * A runtime SCREEN_ON receiver (see [NokkamApplication]) brings the next check
 * forward to one threshold after the screen turns on. It only exists while the
 * process is alive. The alarm chain does not depend on it.
 */
object UsageMonitor {
    const val ACTION_CHECK = "com.example.nokkam.USAGE_CHECK"
    private const val IDLE_MS = 15 * 60_000L
    private const val GOALS_ONLY_IDLE_MS = 30 * 60_000L
    private const val MIN_DELAY_MS = 30_000L

    /** Called after Dart pushes new settings. */
    fun onConfigChanged(context: Context) {
        val store = UsageConfigStore(context)
        val config = store.loadConfig()
        if (!config.anyEnabled) {
            cancel(context)
            store.lastStatus = "off"
            return
        }
        // Check soon so a freshly enabled alert starts working right away.
        schedule(context, MIN_DELAY_MS)
    }

    fun onScreenOn(context: Context) {
        val store = UsageConfigStore(context)
        val config = store.loadConfig()
        if (!config.continuousEnabled) return
        val now = SystemClock.elapsedRealtime()
        val pending = store.nextCheckElapsed
        val wanted = now + config.thresholdMs
        // Keep an earlier pending check. Otherwise pull the next one to a threshold from now.
        if (pending <= now || pending > wanted) schedule(context, config.thresholdMs)
    }

    fun onBoot(context: Context) {
        val store = UsageConfigStore(context)
        store.nextCheckElapsed = 0L // elapsedRealtime restarts at boot.
        if (store.loadConfig().anyEnabled) schedule(context, IDLE_MS)
    }

    /** One check. Safe to call from a receiver; it does a single bounded query. */
    fun runCheck(context: Context) {
        val store = UsageConfigStore(context)
        store.nextCheckElapsed = 0L
        val config = store.loadConfig()
        if (!config.anyEnabled) {
            store.lastStatus = "off"
            return
        }
        val source = UsageSource(context)
        if (!source.hasAccess()) {
            // Usage access was revoked. Stop; the app re-arms when it is opened.
            store.lastStatus = "no_usage_access"
            store.lastCheckAt = System.currentTimeMillis()
            return
        }
        var status = "ok"
        var nextMs: Long? = null
        try {
            val now = System.currentTimeMillis()
            val dayStart = UsageSource.startOfDay(now)
            val events = source.events(dayStart - UsageSource.LOOKBACK_MS, now)
            val intervals = UsageLogic.fold(events, now, source.excludedPackages())
            val eval = AlertLogic.evaluate(
                intervals, now, dayStart, UsageSource.dayKey(now), config, store.loadState()
            )
            if (eval.alerts.isEmpty()) {
                store.saveState(eval.state)
            } else if (UsageNotifier.canNotify(context)) {
                for (alert in eval.alerts) UsageNotifier.post(context, alert, source)
                store.saveState(eval.state)
            } else {
                // Do not mark anything as notified, so it can still fire once notifications are allowed.
                status = "notifications_blocked"
            }
            nextMs = eval.nextCheckInMs
        } catch (e: Exception) {
            status = "error"
        }
        store.lastStatus = status
        store.lastCheckAt = System.currentTimeMillis()

        val idle = if (config.continuousEnabled) IDLE_MS else GOALS_ONLY_IDLE_MS
        val delay = minOf(nextMs ?: idle, idle).coerceAtLeast(MIN_DELAY_MS)
        schedule(context, delay)
    }

    fun schedule(context: Context, delayMs: Long) {
        val store = UsageConfigStore(context)
        val at = SystemClock.elapsedRealtime() + delayMs
        try {
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            // Inexact and non-waking on purpose: never wakes the device, no exact-alarm permission.
            alarms.set(AlarmManager.ELAPSED_REALTIME, at, pendingIntent(context))
            store.nextCheckElapsed = at
        } catch (e: SecurityException) {
            store.nextCheckElapsed = 0L
            store.lastStatus = "error"
        }
    }

    fun cancel(context: Context) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        alarms.cancel(pendingIntent(context))
        UsageConfigStore(context).nextCheckElapsed = 0L
    }

    private fun pendingIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            1,
            Intent(context, UsageCheckReceiver::class.java).setAction(ACTION_CHECK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
}

class UsageCheckReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        Thread {
            try {
                UsageMonitor.runCheck(context.applicationContext)
            } finally {
                pending.finish()
            }
        }.start()
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        UsageMonitor.onBoot(context.applicationContext)
    }
}

/** Registers the runtime-only SCREEN_ON receiver for the life of the process. */
class NokkamApplication : android.app.Application() {
    override fun onCreate() {
        super.onCreate()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                UsageMonitor.onScreenOn(context.applicationContext)
            }
        }
        val filter = IntentFilter(Intent.ACTION_SCREEN_ON)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
    }
}
