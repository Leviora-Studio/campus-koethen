// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

package dev.erikengler.campuskoethen

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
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
        val file = File(path)
        val exif = ExifInterface(path)
        GPS_TAGS.any { exif.getAttribute(it) != null } || hasXmpGps(file)
    } catch (_: Exception) {
        false
    }

    /**
     * Scans the image bytes for an XMP packet carrying GPS properties.
     *
     * Framework `android.media.ExifInterface` does not expose or remove XMP
     * segments across all supported API levels, so we inspect the bytes directly.
     */
    private fun hasXmpGps(file: File): Boolean {
        if (!file.isFile || file.length() <= 0L) return false
        if (file.length() > MAX_SCAN_BYTES) return true
        val text = String(file.readBytes(), Charsets.ISO_8859_1)
        val hasXmpPacket = text.contains("x:xmpmeta", ignoreCase = true) ||
            text.contains("http://ns.adobe.com/xap/", ignoreCase = true)
        if (!hasXmpPacket) return false
        return XMP_GPS_MARKERS.any { text.contains(it, ignoreCase = true) }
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
            val orientation = exif.getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
            for (tag in GPS_TAGS) exif.setAttribute(tag, null)
            exif.saveAttributes()
            if (!hasLocation(copy.absolutePath)) {
                return copy.readBytes()
            }
            // Framework ExifInterface leaves XMP segments intact; re-encode
            // pixels into a metadata-free image and verify before returning.
            val clean = reencodeWithoutMetadata(copy, source.extension, orientation) ?: return null
            copy.writeBytes(clean)
            if (hasLocation(copy.absolutePath)) null else clean
        } catch (_: Exception) {
            null
        } finally {
            copy.delete()
        }
    }

    private fun reencodeWithoutMetadata(
        file: File,
        extension: String,
        orientation: Int,
    ): ByteArray? {
        if (file.length() > MAX_SCAN_BYTES) return null
        val decoded = BitmapFactory.decodeFile(file.absolutePath) ?: return null
        val oriented = applyOrientation(decoded, orientation)
        try {
            val out = ByteArrayOutputStream()
            val format = if (extension.equals("png", ignoreCase = true)) {
                Bitmap.CompressFormat.PNG
            } else {
                Bitmap.CompressFormat.JPEG
            }
            val quality = if (format == Bitmap.CompressFormat.PNG) 100 else 92
            if (!oriented.compress(format, quality, out)) return null
            return out.toByteArray()
        } finally {
            if (oriented !== decoded) oriented.recycle()
            decoded.recycle()
        }
    }

    private fun applyOrientation(bitmap: Bitmap, orientation: Int): Bitmap {
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.setRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.setRotate(-90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.setRotate(270f)
            else -> return bitmap
        }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
    }

    private companion object {
        const val MAX_SCAN_BYTES = 25L * 1024L * 1024L
        val XMP_GPS_MARKERS = listOf(
            "GPSLatitude",
            "GPSLongitude",
            "GPSAltitude",
            "GPSPosition",
            "GPSDestLatitude",
            "GPSDestLongitude",
            "GPSTimeStamp",
            "GPSImgDirection",
            "GPSProcessingMethod",
            "GPSAreaInformation",
        )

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
