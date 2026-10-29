package com.rapidnet.rapidnet

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/** EventSink is only invoked on the Android platform thread. */
object CaptureBridge {
    private val main = Handler(Looper.getMainLooper())
    @Volatile var sink: EventChannel.EventSink? = null
    @Volatile var running = false
    @Volatile var hasViewers = false
    val framePending = AtomicBoolean(false)
    val audioPending = AtomicInteger(0)

    fun event(type: String, message: String? = null) {
        main.post { sink?.success(mapOf("type" to type, "message" to message)) }
    }

    fun frame(jpeg: ByteArray, timestampUs: Long) {
        main.post {
            val target = sink
            if (target != null && running) target.success(mapOf(
                "type" to "video", "data" to jpeg, "timestampUs" to timestampUs
            ))
            else framePending.set(false)
        }
    }

    fun audioState(enabled: Boolean, message: String) {
        main.post { sink?.success(mapOf("type" to "audioState", "enabled" to enabled, "message" to message)) }
    }

    fun audio(pcm: ByteArray, timestampUs: Long) {
        if (!running || !hasViewers || audioPending.get() >= 3) return
        audioPending.incrementAndGet()
        main.post {
            val target = sink
            if (target != null && running && hasViewers) {
                target.success(mapOf("type" to "audio", "data" to pcm,
                    "timestampUs" to timestampUs, "sampleRate" to 48000, "channels" to 2))
            } else audioPending.updateAndGet { (it - 1).coerceAtLeast(0) }
        }
    }
}
