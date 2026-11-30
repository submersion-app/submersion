package app.submersion.transcoder

import android.graphics.RectF

/** A sprite the app drew (issue #5143): a PNG with alpha at [path]. */
class OverlaySprite(val id: Int, val path: String, val width: Int, val height: Int)

/** Where a placement's sprite is [timeMs] into the clip, in display pixels. */
class OverlayKey(val timeMs: Double, val rect: RectF)

/**
 * A sprite drawn from [startMs] up to [endMs], at a rect moving linearly
 * between its [keys]. Mirrors the Dart `OverlayPlacement`.
 */
class OverlayPlacement(
    val spriteId: Int,
    val startMs: Double,
    val endMs: Double,
    keys: List<OverlayKey>,
) {
    val keys = keys.sortedBy { it.timeMs }

    fun isActive(ms: Double) = ms >= startMs && ms < endMs

    fun rectAt(ms: Double): RectF {
        val first = keys.first()
        val last = keys.last()
        if (ms <= first.timeMs) return first.rect
        if (ms >= last.timeMs) return last.rect
        var i = 1
        while (i < keys.size && keys[i].timeMs < ms) i++
        val lo = keys[i - 1]
        val hi = keys[i]
        val t = ((ms - lo.timeMs) / (hi.timeMs - lo.timeMs)).toFloat()
        fun mix(a: Float, b: Float) = a + (b - a) * t
        return RectF(
            mix(lo.rect.left, hi.rect.left),
            mix(lo.rect.top, hi.rect.top),
            mix(lo.rect.right, hi.rect.right),
            mix(lo.rect.bottom, hi.rect.bottom),
        )
    }
}

/** Every sprite and placement of an export's overlay, as the app sends it. */
class OverlayTimeline(val sprites: Map<Int, OverlaySprite>, val placements: List<OverlayPlacement>) {
    /** The placements drawn at [ms] with their rects, in drawing order. */
    fun activeAt(ms: Double): List<Pair<Int, RectF>> =
        placements.filter { it.isActive(ms) }.map { it.spriteId to it.rectAt(ms) }

    companion object {
        /** Null when [raw] is absent or places nothing. */
        fun parse(raw: Map<*, *>?): OverlayTimeline? {
            if (raw == null) return null
            val sprites = (raw["sprites"] as? List<*>).orEmpty().mapNotNull { s ->
                val m = s as? Map<*, *> ?: return@mapNotNull null
                val id = (m["id"] as? Number)?.toInt() ?: return@mapNotNull null
                val path = m["path"] as? String ?: return@mapNotNull null
                val w = (m["w"] as? Number)?.toInt() ?: return@mapNotNull null
                val h = (m["h"] as? Number)?.toInt() ?: return@mapNotNull null
                OverlaySprite(id, path, w, h)
            }.associateBy { it.id }
            val placements = (raw["placements"] as? List<*>).orEmpty().mapNotNull { p ->
                val m = p as? Map<*, *> ?: return@mapNotNull null
                val id = (m["s"] as? Number)?.toInt() ?: return@mapNotNull null
                val a = (m["a"] as? Number)?.toDouble() ?: return@mapNotNull null
                val b = (m["b"] as? Number)?.toDouble() ?: return@mapNotNull null
                val keys = (m["k"] as? List<*>).orEmpty().mapNotNull { k ->
                    val v = (k as? List<*>)?.map { (it as? Number)?.toFloat() }
                    if (v == null || v.size != 5 || v.any { it == null }) return@mapNotNull null
                    OverlayKey(v[0]!!.toDouble(), RectF(v[1]!!, v[2]!!, v[1]!! + v[3]!!, v[2]!! + v[4]!!))
                }
                if (keys.isEmpty()) null else OverlayPlacement(id, a, b, keys)
            }
            if (placements.isEmpty()) return null
            return OverlayTimeline(sprites, placements)
        }

        /**
         * [rate] (bit/s) for a copy of [to] pixels from a source of [from]:
         * in proportion, but not under what keeps [shortSide] clean (2.5
         * Mbit/s to 720p, 5 above), nor over the source's. Mirrors Apple's.
         */
        fun scaledBitrate(rate: Int, from: Int, to: Int, shortSide: Int): Int {
            if (from <= 0 || to >= from) return rate
            val floor = if (shortSide <= 720) 2_500_000 else 5_000_000
            val scaled = (rate.toDouble() * to / from).toInt()
            return minOf(rate, maxOf(scaled, floor))
        }

        /**
         * [width] by [height] with the short side brought down to [shortSide],
         * the aspect kept and both sides even; never larger. Mirrors the Dart
         * `scaledOutputSize`.
         */
        fun scaledSize(width: Int, height: Int, shortSide: Int?): Pair<Int, Int> {
            val short = minOf(width, height)
            if (shortSide == null || short <= shortSide) return width to height
            val scale = shortSide.toDouble() / short
            fun even(v: Double) = Math.round(v / 2).toInt() * 2
            return if (width <= height) {
                shortSide to even(height * scale)
            } else {
                even(width * scale) to shortSide
            }
        }
    }
}
