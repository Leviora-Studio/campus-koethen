package dev.erikengler.campuskoethen

import android.media.MediaDataSource
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * One in-memory audio player (Moodle audio, chat voice messages). Never uses a
 * URL or writes audio to disk. Tells Dart when a session ends.
 */
class MoodleAudioBridge(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "dev.erikengler.campuskoethen/moodle_audio")
    private val probeExecutor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var disposed = false
    private var player: MediaPlayer? = null
    private var session: String? = null
    private var pending: MethodChannel.Result? = null

    init { channel.setMethodCallHandler { call, result ->
        val id = call.argument<String>("id")
        if (id.isNullOrEmpty()) {
            result.error("invalid", "Invalid audio session", null)
        } else when (call.method) {
            "play" -> play(id, call.argument<ByteArray>("bytes"), result)
            "pause" -> control(id, result) { pause() }
            "resume" -> control(id, result) { start() }
            "stop" -> { if (session == id) stop(); result.success(null) }
            "probe" -> probe(call.argument<ByteArray>("bytes"), result)
            "position" -> result.success(
                if (session == id && pending == null) player?.currentPosition ?: 0 else 0
            )
            "seek" -> {
                val ms = call.argument<Int>("ms")
                if (ms == null || ms < 0) result.error("invalid", "Invalid position", null)
                else control(id, result) { seekTo(ms) }
            }
            else -> result.notImplemented()
        }
    } }

    /** The length only, read from memory off the main thread; nothing plays. */
    private fun probe(bytes: ByteArray?, result: MethodChannel.Result) {
        if (disposed) {
            result.error("cancelled", "Audio stopped", null); return
        }
        if (bytes == null || bytes.isEmpty() || bytes.size > 25 * 1024 * 1024) {
            result.error("invalid", "Invalid audio data", null); return
        }
        try {
            probeExecutor.execute {
                val ms = try {
                    MediaMetadataRetriever().run {
                        try {
                            setDataSource(memory(bytes))
                            extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
                        } finally { release() }
                    }
                } catch (_: Exception) { null }
                main.post {
                    if (disposed) return@post
                    if (ms != null && ms > 0 && ms <= Int.MAX_VALUE) result.success(ms.toInt())
                    else result.error("playback", "Audio cannot be played", null)
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("cancelled", "Audio stopped", null)
        }
    }

    private fun memory(bytes: ByteArray) = object : MediaDataSource() {
        override fun getSize(): Long = bytes.size.toLong()
        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
            if (size <= 0) return 0
            if (position < 0 || position >= bytes.size) return -1
            if (offset < 0 || offset > buffer.size) return -1
            val count = minOf(size, bytes.size - position.toInt(), buffer.size - offset)
            if (count <= 0) return 0
            System.arraycopy(bytes, position.toInt(), buffer, offset, count)
            return count
        }
        override fun close() { }
    }

    private fun play(id: String, bytes: ByteArray?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty() || bytes.size > 25 * 1024 * 1024) {
            result.error("invalid", "Invalid audio data", null); return
        }
        stop()
        val data = memory(bytes)
        val created = MediaPlayer()
        player = created
        session = id
        pending = result
        try {
            created.setDataSource(data)
            created.setOnPreparedListener {
                if (player === it) {
                    try { it.start(); pending?.success(null); pending = null }
                    catch (_: Exception) { fail() }
                }
            }
            created.setOnCompletionListener { if (player === it) stop() }
            created.setOnErrorListener { source, _, _ -> if (player === source) fail(); true }
            created.prepareAsync()
        } catch (_: Exception) { fail() }
    }

    private fun control(id: String, result: MethodChannel.Result, action: MediaPlayer.() -> Unit) {
        if (session != id || player == null || pending != null) {
            result.error("unavailable", "Audio is unavailable", null); return
        }
        try { player!!.action(); result.success(null) }
        catch (_: Exception) { result.error("playback", "Audio playback failed", null) }
    }

    private fun fail() {
        pending?.error("playback", "Audio playback failed", null)
        pending = null
        stop()
    }
    fun stop() {
        pending?.error("cancelled", "Audio stopped", null)
        pending = null
        val ended = session
        session = null
        player?.release()
        player = null
        if (ended != null && !disposed) channel.invokeMethod("finished", mapOf("id" to ended))
    }
    fun dispose() {
        disposed = true
        probeExecutor.shutdownNow()
        stop()
        channel.setMethodCallHandler(null)
    }
}
