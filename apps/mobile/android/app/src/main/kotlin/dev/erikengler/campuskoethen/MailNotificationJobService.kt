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
import java.util.UUID

class MailNotificationJobService : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        if (MailNotificationWork.isForeground) return false
        return MailNotificationWork.start(applicationContext) {
            // Let the next periodic check handle network or authentication failures.
            jobFinished(params, false)
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        MailNotificationWork.stopJob()
        return MailNotificationWork.isEnabled(applicationContext)
    }
}

/** All access is on the platform main thread, including JobService callbacks. */
internal object MailNotificationWork {
    private const val CHANNEL = "campus_koethen/mail_notifications"
    private const val NOTIFICATIONS_CHANNEL = "dexterous.com/flutter/local_notifications"
    private const val MAIL_NOTIFICATION_KEY = "mail.new"
    private const val GENERATION = "generation"
    private const val JOB_ID = 0x4D41494C
    private const val PERIOD_MS = 15 * 60 * 1000L
    private val main = Handler(Looper.getMainLooper())
    private var active: Check? = null
    private var rerun = false
    private val recentMailPosts = LruCache<Int, Unit>(64)
    var isForeground = false

    private class Check(val engine: FlutterEngine, val generation: String) {
        var completion: (() -> Unit)? = null
        var timeout: Runnable? = null
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences("mail_notification_job", Context.MODE_PRIVATE)

    private fun generation(context: Context) = preferences(context).getString(GENERATION, null)

    fun isEnabled(context: Context) = generation(context) != null

    fun attach(context: Context, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, reply ->
            when (call.method) {
                "configure" -> {
                    if (configure(context, call.arguments == true)) reply.success(null)
                    else reply.error("schedule_failed", null, null)
                }
                "check" -> {
                    start(context)
                    reply.success(null)
                }
                // Android cancellation already ran synchronously in configure(false).
                "drainDelivery" -> reply.success(null)
                else -> reply.notImplemented()
            }
        }
    }

    private fun mailDeliveryCurrent(context: Context, check: Check): Boolean =
        active === check && check.generation == generation(context)

    private fun cancelRecentMailPosts(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        for (id in recentMailPosts.snapshot().keys) {
            try {
                manager?.cancel(MAIL_NOTIFICATION_KEY, id)
            } catch (_: RuntimeException) {
                // Foreground category cleanup runs independently.
            }
        }
        recentMailPosts.evictAll()
    }

    private fun configure(context: Context, enabled: Boolean): Boolean {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        if (!enabled) {
            preferences(context).edit().remove(GENERATION).apply()
            scheduler.cancel(JOB_ID)
            rerun = false
            active?.let { finish(context, it) }
            cancelRecentMailPosts(context)
            return true
        }
        val newlyEnabled = !isEnabled(context)
        if (newlyEnabled) {
            preferences(context).edit().putString(GENERATION, UUID.randomUUID().toString()).apply()
        }
        val scheduled = scheduler.getPendingJob(JOB_ID) != null ||
            scheduler.schedule(JobInfo.Builder(JOB_ID, ComponentName(context, MailNotificationJobService::class.java))
                .setPeriodic(PERIOD_MS)
                .setPersisted(true)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .build()) == JobScheduler.RESULT_SUCCESS
        if (newlyEnabled) start(context)
        return scheduled
    }

    fun start(context: Context, completion: (() -> Unit)? = null): Boolean {
        val generation = generation(context) ?: return false
        active?.let { running ->
            if (running.generation != generation) rerun = true
            if (completion != null) running.completion = completion
            return true
        }
        val engine = try {
            FlutterEngine(context, null, false)
        } catch (_: RuntimeException) {
            return false
        }
        val check = Check(engine, generation).also { active = it }
        check.completion = completion
        try {
            engine.plugins.add(FlutterSecureStoragePlugin())
            engine.plugins.add(SharedPreferencesPlugin())
            val notifications = FlutterLocalNotificationsPlugin()
            engine.plugins.add(notifications)
            // Gate mail notifications at the final main-thread handoff to the OS.
            MethodChannel(engine.dartExecutor.binaryMessenger, NOTIFICATIONS_CHANNEL)
                .setMethodCallHandler { call, reply ->
                    val mail = call.method == "show" &&
                        call.argument<String>("payload")?.startsWith("v1|$MAIL_NOTIFICATION_KEY|") == true
                    if (mail) {
                        val id = call.argument<Int>("id")
                        if (id == null || !mailDeliveryCurrent(context, check)) {
                            reply.success(null)
                            return@setMethodCallHandler
                        }
                        recentMailPosts.put(id, Unit)
                    }
                    notifications.onMethodCall(call, reply)
                }
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, reply ->
                when (call.method) {
                    "begin" -> reply.success(generation.takeIf { it == generation(context) })
                    "isCurrent" -> reply.success(call.arguments == generation(context))
                    "finish" -> {
                        reply.success(null)
                        main.post { finish(context, check) }
                    }
                    else -> reply.notImplemented()
                }
            }
            val loader = FlutterInjector.instance().flutterLoader()
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "mailNotificationEntryPoint"),
            )
            check.timeout = Runnable { finish(context, check) }.also { main.postDelayed(it, 27_000) }
        } catch (_: RuntimeException) {
            // Defer completion until JobService.onStartJob has returned.
            main.post { finish(context, check) }
        }
        return true
    }

    fun stopJob() {
        val check = active ?: return
        if (check.completion == null) return
        check.completion = null
        rerun = false
        dispose(check)
    }

    private fun finish(context: Context, check: Check) {
        if (active !== check) return
        dispose(check)
        check.completion?.invoke()
        if (rerun) {
            rerun = false
            start(context)
        }
    }

    private fun dispose(check: Check) {
        active = null
        check.timeout?.let(main::removeCallbacks)
        check.engine.destroy()
    }
}
