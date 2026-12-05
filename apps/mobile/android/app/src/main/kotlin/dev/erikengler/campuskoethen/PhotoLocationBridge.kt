// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

package dev.erikengler.campuskoethen

import android.media.ExifInterface
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Finds and removes the GPS metadata of a photo the user chose for a chat.
 * The cleaned copy is written to a private temporary file in the app's cache,
 * read back, checked and deleted before the bytes are returned.
 */
class PhotoLocationBridge(messenger: BinaryMessenger, private val cache: File) {
    private val worker = Executors.newSingleThreadExecutor()
    private val ui = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "campus_koethen/photo_location").setMethodCallHandler { call, reply ->
            val path = call.argument<String>("path")
            if (path.isNullOrEmpty()) {
                reply.error("invalid", null, null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "hasLocation" -> worker.execute {
                    val found = hasLocation(path)
                    ui.post { reply.success(found) }
                }
                "withoutLocation" -> worker.execute {
                    val bytes = withoutLocation(path)
                    ui.post {
                        if (bytes == null) reply.error("failed", null, null) else reply.success(bytes)
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    fun dispose() = worker.shutdown()

    private fun hasLocation(path: String): Boolean = try {
        val exif = ExifInterface(path)
        GPS_TAGS.any { exif.getAttribute(it) != null }
    } catch (_: Exception) {
        false
    }

    /** Same format, GPS removed; `null` when that was not possible. */
    private fun withoutLocation(path: String): ByteArray? {
        val source = File(path)
        val suffix = source.extension.takeIf { it.isNotEmpty() }?.let { ".$it" }
        val copy = try {
            File.createTempFile("photo-", suffix, cache)
        } catch (_: Exception) {
            return null
        }
        return try {
            source.copyTo(copy, overwrite = true)
            val exif = ExifInterface(copy.absolutePath)
            for (tag in GPS_TAGS) exif.setAttribute(tag, null)
            exif.saveAttributes()
            if (hasLocation(copy.absolutePath)) null else copy.readBytes()
        } catch (_: Exception) {
            null
        } finally {
            copy.delete()
        }
    }

    private companion object {
        val GPS_TAGS = listOf(
            ExifInterface.TAG_GPS_ALTITUDE,
            ExifInterface.TAG_GPS_ALTITUDE_REF,
            ExifInterface.TAG_GPS_AREA_INFORMATION,
            ExifInterface.TAG_GPS_DATESTAMP,
            ExifInterface.TAG_GPS_DEST_BEARING,
            ExifInterface.TAG_GPS_DEST_BEARING_REF,
            ExifInterface.TAG_GPS_DEST_DISTANCE,
            ExifInterface.TAG_GPS_DEST_DISTANCE_REF,
            ExifInterface.TAG_GPS_DEST_LATITUDE,
            ExifInterface.TAG_GPS_DEST_LATITUDE_REF,
            ExifInterface.TAG_GPS_DEST_LONGITUDE,
            ExifInterface.TAG_GPS_DEST_LONGITUDE_REF,
            ExifInterface.TAG_GPS_DIFFERENTIAL,
            ExifInterface.TAG_GPS_DOP,
            ExifInterface.TAG_GPS_IMG_DIRECTION,
            ExifInterface.TAG_GPS_IMG_DIRECTION_REF,
            ExifInterface.TAG_GPS_LATITUDE,
            ExifInterface.TAG_GPS_LATITUDE_REF,
            ExifInterface.TAG_GPS_LONGITUDE,
            ExifInterface.TAG_GPS_LONGITUDE_REF,
            ExifInterface.TAG_GPS_MAP_DATUM,
            ExifInterface.TAG_GPS_MEASURE_MODE,
            ExifInterface.TAG_GPS_PROCESSING_METHOD,
            ExifInterface.TAG_GPS_SATELLITES,
            ExifInterface.TAG_GPS_SPEED,
            ExifInterface.TAG_GPS_SPEED_REF,
            ExifInterface.TAG_GPS_STATUS,
            ExifInterface.TAG_GPS_TIMESTAMP,
            ExifInterface.TAG_GPS_TRACK,
            ExifInterface.TAG_GPS_TRACK_REF,
            ExifInterface.TAG_GPS_VERSION_ID,
        )
    }
}
