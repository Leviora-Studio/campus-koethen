package dev.erikengler.campuskoethen

import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.LruCache
import com.dexterous.flutterlocalnotifications.FlutterLocalNotificationsPlugin
import com.it_nomads.fluttersecurestorage.FlutterSecureStoragePlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin

/**
 * Generic local background refresh (ADR-0001, addendum of 05.12.2026).
 *
 * JobScheduler — the system service WorkManager builds on — runs a headless
 * Flutter engine at `backgroundRefreshEntryPoint` roughly every 15 minutes
 * when the network is available. No push service, no token, no server side.
 */
class BackgroundRefreshJobService : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        if (BackgroundRefreshWork.isForeground) return false
        return BackgroundRefreshWork.start(applicationContext) {
            // Failures wait for the next periodic run.
            jobFinished(params, false)
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        BackgroundRefreshWork.stopJob()
        return BackgroundRefreshWork.isEnabled(applicationContext)
    }
}

/** All access is on the platform main thread, including JobService callbacks. */
internal object BackgroundRefreshWork {
    private const val CHANNEL = "campus_koethen/background_refresh"
    private const val NOTIFICATIONS_CHANNEL = "dexterous.com/flutter/local_notifications"
    private const val ENABLED = "enabled"
    private const val TALK_BLOCKED = "talkDeliveryBlocked"
    private const val TALK_NOTIFICATION_KEY = "talk.message"
    private const val JOB_ID = 0x42475246
    private const val PERIOD_MS = 15 * 60 * 1000L
    private val main = Handler(Looper.getMainLooper())
    private var active: Run? = null
    private var talkGeneration = 0L
    private val recentTalkPosts = LruCache<Int, Unit>(64)
    var isForeground = false

    private class Run(val engine: FlutterEngine) {
        var completion: (() -> Unit)? = null
        var timeout: Runnable? = null
        var talkGeneration: Long? = null
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences("background_refresh_job", Context.MODE_PRIVATE)

    fun isEnabled(context: Context) = preferences(context).getBoolean(ENABLED, false)

    private fun talkBlocked(context: Context) = preferences(context).getBoolean(TALK_BLOCKED, false)

    private fun talkDeliveryCurrent(context: Context, run: Run) =
        active === run && run.talkGeneration == talkGeneration && !talkBlocked(context)

    fun attach(context: Context, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, reply ->
            when (call.method) {
                "configure" -> {
                    if (configure(context, call.arguments == true)) reply.success(null)
                    else reply.error("schedule_failed", null, null)
                }
                "setTalkNotificationDelivery" -> {
                    val blocked = call.arguments != true
                    talkGeneration++
                    preferences(context).edit().putBoolean(TALK_BLOCKED, blocked).apply()
                    if (blocked) cancelRecentTalkPosts(context)
                    reply.success(null)
                }
                // The native handler has already submitted cancellation of recent posts.
                "drainTalkNotificationDelivery" -> reply.success(null)
                else -> reply.notImplemented()
            }
        }
    }

    private fun cancelRecentTalkPosts(context: Context) {
        // A post sent to NotificationManager can still be queued in the system
        // and missing from the foreground's list of delivered notifications.
        val manager = context.getSystemService(NotificationManager::class.java)
        for (id in recentTalkPosts.snapshot().keys) {
            try {
                manager?.cancel(TALK_NOTIFICATION_KEY, id)
            } catch (_: RuntimeException) {
                // The foreground still tries category cleanup and clears the credential.
            }
        }
        recentTalkPosts.evictAll()
    }

    private fun configure(context: Context, enabled: Boolean): Boolean {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        preferences(context).edit().putBoolean(ENABLED, enabled).apply()
        if (!enabled) {
            scheduler.cancel(JOB_ID)
            return true
        }
        return scheduler.getPendingJob(JOB_ID) != null ||
            scheduler.schedule(JobInfo.Builder(JOB_ID, ComponentName(context, BackgroundRefreshJobService::class.java))
                .setPeriodic(PERIOD_MS)
                .setPersisted(true)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .build()) == JobScheduler.RESULT_SUCCESS
    }

    fun start(context: Context, completion: (() -> Unit)? = null): Boolean {
        if (!isEnabled(context)) return false
        active?.let { running ->
            if (completion != null) running.completion = completion
            return true
        }
        val engine = try {
            FlutterEngine(context, null, false)
        } catch (_: RuntimeException) {
            return false
        }
        val run = Run(engine).also { active = it }
        run.completion = completion
        try {
            engine.plugins.add(FlutterSecureStoragePlugin())
            engine.plugins.add(SharedPreferencesPlugin())
            val notifications = FlutterLocalNotificationsPlugin()
            engine.plugins.add(notifications)
            // Guard the plugin's actual main-thread handoff while retaining its
            // notification channels, visibility and tap routing.
            MethodChannel(engine.dartExecutor.binaryMessenger, NOTIFICATIONS_CHANNEL)
                .setMethodCallHandler { call, reply ->
                    val talk = call.method == "show" &&
                        call.argument<String>("payload")?.startsWith("v1|$TALK_NOTIFICATION_KEY|") == true
                    if (talk) {
                        val id = call.argument<Int>("id")
                        if (id == null || !talkDeliveryCurrent(context, run)) {
                            reply.success(null)
                            return@setMethodCallHandler
                        }
                        recentTalkPosts.put(id, Unit)
                    }
                    notifications.onMethodCall(call, reply)
                }
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, reply ->
                when (call.method) {
                    "begin" -> reply.success(isEnabled(context))
                    "beginTalkNotificationDelivery" -> {
                        if (active === run && run.talkGeneration == null) {
                            run.talkGeneration = talkGeneration
                        }
                        reply.success(talkDeliveryCurrent(context, run))
                    }
                    "isTalkNotificationDeliveryCurrent" -> reply.success(talkDeliveryCurrent(context, run))
                    "finish" -> {
                        reply.success(null)
                        main.post { finish(run) }
                    }
                    else -> reply.notImplemented()
                }
            }
            val loader = FlutterInjector.instance().flutterLoader()
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundRefreshEntryPoint"),
            )
            run.timeout = Runnable { finish(run) }.also { main.postDelayed(it, 27_000) }
        } catch (_: RuntimeException) {
            // Defer completion until JobService.onStartJob has returned.
            main.post { finish(run) }
        }
        return true
    }

    fun stopJob() {
        val run = active ?: return
        if (run.completion == null) return
        run.completion = null
        dispose(run)
    }

    private fun finish(run: Run) {
        if (active !== run) return
        dispose(run)
        run.completion?.invoke()
    }

    private fun dispose(run: Run) {
        active = null
        run.timeout?.let(main::removeCallbacks)
        run.engine.destroy()
    }
}
