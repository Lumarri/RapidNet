package com.rapidnet.rapidnet

import kotlin.math.min
import kotlin.math.roundToInt

/** Resolution labels refer to the short side (720p), preserving the source
 * aspect ratio and all its content. Never upscale a smaller capture region. */
object CaptureSize {
    fun forSource(width: Int, height: Int, shortEdge: Int): Pair<Int, Int> {
        require(width > 0 && height > 0) { "La captura debe tener dimensiones positivas." }
        require(shortEdge >= 0) { "La resolución no puede ser negativa." }
        val scale = if (shortEdge == 0) 1.0
            else min(1.0, shortEdge.toDouble() / min(width, height))
        return Pair((width * scale).roundToInt().coerceAtLeast(1),
            (height * scale).roundToInt().coerceAtLeast(1))
    }
}
