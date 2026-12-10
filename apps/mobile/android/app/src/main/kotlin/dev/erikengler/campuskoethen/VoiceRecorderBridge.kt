// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

package dev.erikengler.campuskoethen

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Records a chat voice message while the user holds the recording open: AAC,
 * mono, into a private temporary file in the app's cache that Dart sends or
 * discards. Asks for the microphone only when a recording starts.
 */
class VoiceRecorderBridge(messenger: BinaryMessenger, private val activity: Activity) {
    private val channel = MethodChannel(messenger, "campus_koethen/voice_recorder")
    private var recorder: MediaRecorder? = null
    private var file: File? = null
    private var startedAt = 0L
    private var pendingStart: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "start" -> start(reply)
                "stop" -> stop(reply)
                "cancel" -> {
                    cancel()
                    reply.success(null)
                }
                else -> reply.notImplemented()
            }
        }
    }

    /** Forwarded from the activity; resumes a start that waited for access. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != REQUEST_MICROPHONE) return
        val reply = pendingStart ?: return
        pendingStart = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            begin(reply)
        } else {
            reply.error("denied", null, null)
        }
    }

    private fun start(reply: MethodChannel.Result) {
        when {
            recorder != null || pendingStart != null -> reply.error("busy", null, null)
            activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED -> begin(reply)
            else -> {
                pendingStart = reply
                activity.requestPermissions(
                    arrayOf(Manifest.permission.RECORD_AUDIO),
                    REQUEST_MICROPHONE,
                )
            }
        }
    }

    private fun begin(reply: MethodChannel.Result) {
        val target = try {
            File.createTempFile("voice-", ".m4a", activity.cacheDir)
        } catch (_: Exception) {
            reply.error("unavailable", null, null)
            return
        }
        val created = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(activity)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }
        try {
            created.setAudioSource(MediaRecorder.AudioSource.MIC)
            created.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            created.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            created.setAudioChannels(1)
            created.setAudioSamplingRate(44_100)
            created.setAudioEncodingBitRate(64_000)
            created.setOutputFile(target.absolutePath)
            created.prepare()
            created.start()
            recorder = created
            file = target
            startedAt = SystemClock.elapsedRealtime()
            reply.success(null)
        } catch (_: Exception) {
            created.release()
            target.delete()
            reply.error("unavailable", null, null)
        }
    }

    private fun stop(reply: MethodChannel.Result) {
        val current = recorder
        val target = file
        if (current == null || target == null) {
            reply.error("unavailable", null, null)
            return
        }
        val duration = SystemClock.elapsedRealtime() - startedAt
        recorder = null
        file = null
        try {
            current.stop()
            reply.success(mapOf("path" to target.absolutePath, "durationMs" to duration.toInt()))
        } catch (_: RuntimeException) {
            // Stopping right after starting leaves no valid file.
            target.delete()
            reply.error("tooShort", null, null)
        } finally {
            current.release()
        }
    }

    fun cancel() {
        val current = recorder ?: return
        recorder = null
        try {
            current.stop()
        } catch (_: RuntimeException) {
            // Nothing usable was recorded; the file is deleted below either way.
        }
        current.release()
        file?.delete()
        file = null
    }

    fun dispose() {
        pendingStart?.error("cancelled", null, null)
        pendingStart = null
        cancel()
        channel.setMethodCallHandler(null)
    }

    private companion object {
        const val REQUEST_MICROPHONE = 4711
    }
}
