package app.submersion.vision

import android.content.Context
import android.graphics.ImageFormat
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.SystemClock
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A frame and the time it is shown, in milliseconds. */
class TimedFrame(val ms: Int, val frame: Frame)

/**
 * Pass 1's frames (issue #5141): one video decoded in order by a single
 * [MediaCodec] that stays open while the chunk is read, as the design's
 * task B11 asked. [MediaMetadataRetriever][android.media.MediaMetadataRetriever]
 * sets up a decoder for every frame and decodes from the keyframe before it,
 * which on a phone such as the Poco X6 Pro left a 10-second chunk of 4K
 * video running for minutes.
 *
 * Frames come out of the decoder in the order they are shown; each one is
 * fitted so its longer side is at most the size asked and turned as the
 * player shows the video. Any failure here is thrown, and [VideoFrames]
 * goes back to the retriever for the rest of that video. Used from one
 * thread at a time.
 */
class SequentialFrames private constructor(
    private val extractor: MediaExtractor,
    private val codec: MediaCodec,
    private val rotation: Int,
) {
    private val info = MediaCodec.BufferInfo()
    private var colours = Colours.forFormat(codec.outputFormat)
    private var inputDone = false
    private var outputDone = false

    /** When the last frame handed out is shown, or null before the first. */
    private var lastUs: Long? = null

    /**
     * The first frame shown at or after [atOrAfterMs], with its own time,
     * or null at the end of the video. Reading on from the frame before
     * decodes only what lies between; a time at or before it seeks.
     */
    fun next(atOrAfterMs: Int, maxSide: Int): TimedFrame? {
        val targetUs = atOrAfterMs.toLong() * 1000
        val last = lastUs
        if (last == null || targetUs <= last) seek(targetUs)
        if (outputDone) return null
        var stalledSince = SystemClock.elapsedRealtime()
        while (true) {
            if (!inputDone) feed()
            val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
            when {
                index >= 0 -> {
                    stalledSince = SystemClock.elapsedRealtime()
                    val end = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                    // Only a bare end marker is no frame: some decoders give an
                    // image buffer a size of 0.
                    val frameHere = !end || info.size > 0
                    if (frameHere && info.presentationTimeUs >= targetUs) {
                        val shownUs = info.presentationTimeUs
                        val frame = try {
                            codec.getOutputImage(index)?.let { image ->
                                try {
                                    convert(image, maxSide)
                                } finally {
                                    image.close()
                                }
                            }
                        } finally {
                            codec.releaseOutputBuffer(index, false)
                        }
                            ?: throw FrameException("decode_failed", "the decoder gave frames in an unreadable layout")
                        lastUs = shownUs
                        if (end) outputDone = true
                        return TimedFrame((shownUs / 1000).toInt(), frame)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (end) {
                        outputDone = true
                        return null
                    }
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED ->
                    colours = Colours.forFormat(codec.outputFormat)
                // A decoder that gives nothing for this long has stopped: the
                // chunk fails rather than waiting for ever.
                SystemClock.elapsedRealtime() - stalledSince > STALL_MS ->
                    throw FrameException("decode_failed", "the decoder stopped giving frames")
            }
        }
    }

    fun close() {
        try {
            codec.stop()
        } catch (_: Exception) {
        }
        try {
            codec.release()
        } catch (_: Exception) {
        }
        try {
            extractor.release()
        } catch (_: Exception) {
        }
    }

    private fun seek(targetUs: Long) {
        extractor.seekTo(targetUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        codec.flush()
        inputDone = false
        outputDone = false
        lastUs = null
    }

    /** Hands the decoder the next sample, if it has room for one. */
    private fun feed() {
        val index = codec.dequeueInputBuffer(TIMEOUT_US)
        if (index < 0) return
        val buffer = codec.getInputBuffer(index)
            ?: throw FrameException("decode_failed", "the decoder gave no input buffer")
        val size = extractor.readSampleData(buffer, 0)
        if (size < 0) {
            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            inputDone = true
        } else {
            codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
            extractor.advance()
        }
    }

    /**
     * [image] as RGBA, its longer side at most [maxSide], turned as shown;
     * null when its layout is not 8-bit 4:2:0.
     */
    private fun convert(image: Image, maxSide: Int): Frame? {
        if (image.format != ImageFormat.YUV_420_888 || image.planes.size < 3) return null
        val crop = image.cropRect
        val stored = Yuv420(image.planes, crop.left, crop.top, crop.width(), crop.height())
        val small = stored.toRgba(maxSide, colours)
        return turned(small, rotation)
    }

    companion object {
        private const val TIMEOUT_US = 10_000L
        private const val STALL_MS = 10_000L

        /**
         * Opens [path], a file path or a `content://` URI, ready to decode.
         * Throws when it has no video track or no decoder will take it.
         */
        fun open(context: Context, path: String, rotation: Int): SequentialFrames {
            val extractor = MediaExtractor()
            var codec: MediaCodec? = null
            try {
                if (path.startsWith("content://")) {
                    extractor.setDataSource(context, Uri.parse(path), null)
                } else {
                    extractor.setDataSource(path)
                }
                val track = (0 until extractor.trackCount).firstOrNull {
                    extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
                } ?: throw FrameException("decode_failed", "no video track")
                extractor.selectTrack(track)
                val format = extractor.getTrackFormat(track)
                val mime = format.getString(MediaFormat.KEY_MIME)!!
                Colours.refuseHdr(format)
                format.setInteger(
                    MediaFormat.KEY_COLOR_FORMAT,
                    MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
                )
                val name = MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(format)
                codec = if (name != null) MediaCodec.createByCodecName(name) else MediaCodec.createDecoderByType(mime)
                codec.configure(format, null, null, 0)
                codec.start()
                return SequentialFrames(extractor, codec, rotation)
            } catch (e: Exception) {
                try {
                    codec?.release()
                } catch (_: Exception) {
                }
                extractor.release()
                throw e
            }
        }
    }
}

/** How the decoder's YUV maps to RGB: its matrix and its range. */
class Colours(private val kr: Double, private val kb: Double, private val full: Boolean) {
    private val kg = 1 - kr - kb
    private val rv = 2 * (1 - kr)
    private val gu = 2 * kb * (1 - kb) / kg
    private val gv = 2 * kr * (1 - kr) / kg
    private val bu = 2 * (1 - kb)

    /** One pixel as RGBA, written to [out] at [at]. */
    fun write(y: Int, u: Int, v: Int, out: ByteArray, at: Int) {
        val luma: Double
        val cb: Double
        val cr: Double
        if (full) {
            luma = y.toDouble()
            cb = (u - 128).toDouble()
            cr = (v - 128).toDouble()
        } else {
            luma = (y - 16) * (255.0 / 219.0)
            cb = (u - 128) * (255.0 / 224.0)
            cr = (v - 128) * (255.0 / 224.0)
        }
        out[at] = clamp(luma + rv * cr)
        out[at + 1] = clamp(luma - gu * cb - gv * cr)
        out[at + 2] = clamp(luma + bu * cb)
        out[at + 3] = 0xFF.toByte()
    }

    private fun clamp(value: Double): Byte = value.roundToInt().coerceIn(0, 255).toByte()

    companion object {
        /**
         * The matrix and range [format] names. One that names no matrix is
         * taken as Android's own decoders take it: BT.601 up to 720 by 576,
         * BT.709 above; and limited range unless it says full.
         */
        fun forFormat(format: MediaFormat): Colours {
            refuseHdr(format)
            val standard = intOrNull(format, MediaFormat.KEY_COLOR_STANDARD)
            val range = intOrNull(format, MediaFormat.KEY_COLOR_RANGE)
            val standardDefinition =
                (intOrNull(format, MediaFormat.KEY_WIDTH) ?: 0) <= 720 &&
                    (intOrNull(format, MediaFormat.KEY_HEIGHT) ?: 0) <= 576
            val full = range == MediaFormat.COLOR_RANGE_FULL
            return when (standard) {
                MediaFormat.COLOR_STANDARD_BT709 -> Colours(0.2126, 0.0722, full)
                MediaFormat.COLOR_STANDARD_BT601_PAL,
                MediaFormat.COLOR_STANDARD_BT601_NTSC -> Colours(0.299, 0.114, full)
                MediaFormat.COLOR_STANDARD_BT2020 -> Colours(0.2627, 0.0593, full)
                else -> if (standardDefinition) Colours(0.299, 0.114, full) else Colours(0.2126, 0.0722, full)
            }
        }

        /**
         * HDR needs tone mapping this conversion does not do: such video is
         * left to the retriever. Checked on the track, and again on the
         * decoder's output, since a decoder may not pass the transfer on.
         */
        fun refuseHdr(format: MediaFormat) {
            when (intOrNull(format, MediaFormat.KEY_COLOR_TRANSFER)) {
                MediaFormat.COLOR_TRANSFER_ST2084, MediaFormat.COLOR_TRANSFER_HLG ->
                    throw FrameException("decode_failed", "HDR video is read by the retriever")
            }
        }

        private fun intOrNull(format: MediaFormat, key: String): Int? =
            if (format.containsKey(key)) format.getInteger(key) else null
    }
}

/**
 * The visible part of an 8-bit 4:2:0 [Image]: [width] by [height] from
 * ([left], [top]). The planes are read in place: copying them would make
 * megabytes of garbage a frame on a phone near its memory floor.
 */
private class Yuv420(planes: Array<Image.Plane>, val left: Int, val top: Int, val width: Int, val height: Int) {
    private val y: ByteBuffer = planes[0].buffer
    private val u: ByteBuffer = planes[1].buffer
    private val v: ByteBuffer = planes[2].buffer
    private val yRow = planes[0].rowStride
    private val yStep = planes[0].pixelStride
    private val uRow = planes[1].rowStride
    private val uStep = planes[1].pixelStride
    private val vRow = planes[2].rowStride
    private val vStep = planes[2].pixelStride

    /**
     * RGBA, the longer side at most [maxSide], each pixel the mean of the
     * block of stored pixels it covers (at most 4 by 4 of them read).
     */
    fun toRgba(maxSide: Int, colours: Colours): Frame {
        val longer = max(width, height)
        val scale = min(1.0, maxSide.toDouble() / longer)
        val outWidth = max(1, (width * scale).roundToInt())
        val outHeight = max(1, (height * scale).roundToInt())
        val out = ByteArray(outWidth * outHeight * 4)
        for (oy in 0 until outHeight) {
            val y0 = oy * height / outHeight
            val y1 = max(y0 + 1, (oy + 1) * height / outHeight)
            val yStride = max(1, (y1 - y0) / 4)
            for (ox in 0 until outWidth) {
                val x0 = ox * width / outWidth
                val x1 = max(x0 + 1, (ox + 1) * width / outWidth)
                val xStride = max(1, (x1 - x0) / 4)
                var sum = 0
                var count = 0
                var sy = y0
                while (sy < y1) {
                    val row = (top + sy) * yRow
                    var sx = x0
                    while (sx < x1) {
                        sum += y.get(row + (left + sx) * yStep).toInt() and 0xFF
                        count++
                        sx += xStride
                    }
                    sy += yStride
                }
                // Chroma at the block's centre: it is stored at half the size.
                val cx = (left + (x0 + x1) / 2) / 2
                val cy = (top + (y0 + y1) / 2) / 2
                val cu = u.get(cy * uRow + cx * uStep).toInt() and 0xFF
                val cv = v.get(cy * vRow + cx * vStep).toInt() and 0xFF
                colours.write(sum / count, cu, cv, out, (oy * outWidth + ox) * 4)
            }
        }
        return Frame(outWidth, outHeight, out)
    }
}

/** [frame] turned clockwise by [degrees] (0, 90, 180 or 270). */
internal fun turned(frame: Frame, degrees: Int): Frame {
    if (degrees != 90 && degrees != 180 && degrees != 270) return frame
    val w = frame.width
    val h = frame.height
    val quarter = degrees != 180
    val outWidth = if (quarter) h else w
    val outHeight = if (quarter) w else h
    val out = ByteArray(frame.rgba.size)
    for (dy in 0 until outHeight) {
        for (dx in 0 until outWidth) {
            val sx = when (degrees) {
                90 -> dy
                180 -> w - 1 - dx
                else -> w - 1 - dy
            }
            val sy = when (degrees) {
                90 -> h - 1 - dx
                180 -> h - 1 - dy
                else -> dx
            }
            System.arraycopy(frame.rgba, (sy * w + sx) * 4, out, (dy * outWidth + dx) * 4, 4)
        }
    }
    return Frame(outWidth, outHeight, out)
}
