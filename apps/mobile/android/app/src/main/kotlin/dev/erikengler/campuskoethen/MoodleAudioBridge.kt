package dev.erikengler.campuskoethen

import android.media.MediaDataSource
import android.media.MediaPlayer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * One in-memory audio player (Moodle audio, chat voice messages). Never uses a
 * URL or writes audio to disk. Tells Dart when a session ends.
 */
class MoodleAudioBridge(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "dev.erikengler.campuskoethen/moodle_audio")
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
            else -> result.notImplemented()
        }
    } }

    private fun play(id: String, bytes: ByteArray?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty() || bytes.size > 25 * 1024 * 1024) {
            result.error("invalid", "Invalid audio data", null); return
        }
        stop()
        val data = object : MediaDataSource() {
            override fun getSize(): Long = bytes.size.toLong()
            override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
                if (position < 0 || position >= bytes.size) return -1
                val count = minOf(size, bytes.size - position.toInt())
                System.arraycopy(bytes, position.toInt(), buffer, offset, count)
                return count
            }
            override fun close() { }
        }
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
        if (ended != null) channel.invokeMethod("finished", mapOf("id" to ended))
    }
    fun dispose() { stop(); channel.setMethodCallHandler(null) }
}
