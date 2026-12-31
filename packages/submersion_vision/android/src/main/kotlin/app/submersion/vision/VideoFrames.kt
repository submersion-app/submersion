package app.submersion.vision

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.util.Log
import java.nio.ByteBuffer
import kotlin.math.max

/** RGBA pixels of one frame, rows top to bottom. */
class Frame(val width: Int, val height: Int, val rgba: ByteArray)

/**
 * One opened video's frames. Pass 1 ([next]) reads them in order with
 * [SequentialFrames] (issue #5141); pass 2 ([frame]) reads each one with
 * [MediaMetadataRetriever] at the exact time asked (`OPTION_CLOSEST`), as
 * `FrameExtractor.kt` in the transcoder reads them, as does pass 1 for a
 * video the decoder cannot read in order. Frames are turned as the player
 * shows the video, and fitted so the longer side is at most the size asked.
 * Read-only: neither reader writes the video. Used from one thread at a
 * time.
 */
class VideoFrames private constructor(
    private val context: Context,
    private val path: String,
    private val retriever: MediaMetadataRetriever,
    private val naturalWidth: Int,
    private val naturalHeight: Int,
    private val rotation: Int,
    val durationMs: Int,
) {
    /** The video's size as the player shows it, after its rotation. */
    val shownWidth: Int get() = if (quarterTurn) naturalHeight else naturalWidth
    val shownHeight: Int get() = if (quarterTurn) naturalWidth else naturalHeight

    private val quarterTurn: Boolean get() = rotation == 90 || rotation == 270

    /** Pass 1's decoder, opened on its first frame. */
    private var sequential: SequentialFrames? = null

    /** Set once the decoder has failed: the retriever reads the rest. */
    private var sequentialFailed = unreadableInOrder[path] != null

    /**
     * Pass 1: the first frame shown at or after [atOrAfterMs], with its own
     * time, or null at the end of the video. A video the decoder cannot
     * read in order is read a frame at a time instead, each frame reported
     * at the time asked (the closest one, at most half a frame earlier).
     */
    fun next(atOrAfterMs: Int, maxSide: Int): TimedFrame? {
        if (!sequentialFailed) {
            try {
                val reader = sequential ?: SequentialFrames.open(context, path, rotation).also { sequential = it }
                return reader.next(atOrAfterMs, maxSide)
            } catch (e: Exception) {
                Log.w(TAG, "Reading frames one at a time: ${e.message ?: e}")
                sequentialFailed = true
                unreadableInOrder[path] = Unit
                sequential?.close()
                sequential = null
            }
        }
        return frame(atOrAfterMs, maxSide)?.let { TimedFrame(atOrAfterMs, it) }
    }

    /** The frame shown at [ms], or null when it cannot be read. */
    fun frame(ms: Int, maxSide: Int): Frame? {
        val us = ms.toLong() * 1000
        // A square box, so a frame the retriever has already turned keeps
        // its longer side at the size asked.
        val side = minOf(maxSide, max(naturalWidth, naturalHeight))
        val decoded: Bitmap = (
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                retriever.getScaledFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST, side, side)
            } else {
                retriever.getFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST)
            }
            ) ?: return null
        val shown = shown(decoded, maxSide)
        if (shown !== decoded) decoded.recycle()
        val argb = if (shown.config == Bitmap.Config.ARGB_8888) shown else shown.copy(Bitmap.Config.ARGB_8888, false)
        if (argb !== shown) shown.recycle()
        // ARGB_8888 is stored R, G, B, A in memory.
        val buffer = ByteBuffer.allocate(argb.byteCount)
        argb.copyPixelsToBuffer(buffer)
        val frame = Frame(argb.width, argb.height, buffer.array())
        argb.recycle()
        return frame
    }

    fun close() {
        sequential?.close()
        sequential = null
        try {
            retriever.release()
        } catch (_: Exception) {
        }
    }

    /**
     * [bitmap] fitted within [maxSide] and turned as the player shows it.
     * The retriever turns frames itself; a quarter-turned video whose frame
     * still has the stored shape is turned here, so either way the frame
     * matches the player. A half turn (180) is left to the retriever, which
     * applies every angle (AOSP's android_media_MediaMetadataRetriever.cpp
     * rotates by the frame's mRotationAngle): its shape cannot show whether
     * it was turned, and turning it here again would show it upside down.
     */
    private fun shown(bitmap: Bitmap, maxSide: Int): Bitmap {
        val landscapeShown = shownWidth >= shownHeight
        val landscapeNow = bitmap.width >= bitmap.height
        val turn = quarterTurn && landscapeShown != landscapeNow && naturalWidth != naturalHeight
        val degrees = if (turn) rotation else 0
        val longer = max(bitmap.width, bitmap.height)
        val scale = minOf(1.0, maxSide.toDouble() / longer).toFloat()
        if (degrees == 0 && scale == 1f) return bitmap
        val matrix = Matrix().apply {
            postScale(scale, scale)
            postRotate(degrees.toFloat())
        }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
    }

    companion object {
        private const val TAG = "SubmersionVision"

        /** How many videos [unreadableInOrder] remembers. */
        private const val UNREADABLE_KEPT = 32

        /**
         * Videos the decoder could not read in order, most recently failed
         * last: each chunk opens the video again, and goes straight to the
         * retriever rather than set up a decoder that will fail. Only the
         * latest [UNREADABLE_KEPT] are kept, so a long session cannot grow
         * it and a stale entry (a `content://` URI reused for another video)
         * ages out; the cost of a stale one is only the slower reader. Read
         * and written on the plugin's one thread.
         */
        private val unreadableInOrder = object : LinkedHashMap<String, Unit>(16, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Unit>?): Boolean =
                size > UNREADABLE_KEPT
        }

        /** Opens [path], a file path or a `content://` URI. */
        fun open(context: Context, path: String): VideoFrames {
            val retriever = MediaMetadataRetriever()
            try {
                if (path.startsWith("content://")) {
                    retriever.setDataSource(context, Uri.parse(path))
                } else {
                    retriever.setDataSource(path)
                }
                fun meta(key: Int) = retriever.extractMetadata(key)?.toIntOrNull()
                val width = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                val height = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                val duration = meta(MediaMetadataRetriever.METADATA_KEY_DURATION)
                if (width == null || height == null || width <= 0 || height <= 0) {
                    throw FrameException("decode_failed", "no video track")
                }
                if (duration == null || duration < 0) {
                    throw FrameException("decode_failed", "no readable length")
                }
                val rotation = ((meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION) ?: 0) % 360 + 360) % 360
                return VideoFrames(context, path, retriever, width, height, rotation, duration)
            } catch (e: Exception) {
                try {
                    retriever.release()
                } catch (_: Exception) {
                }
                if (e is FrameException) throw e
                throw FrameException("decode_failed", e.message ?: "the video could not be opened")
            }
        }
    }
}
