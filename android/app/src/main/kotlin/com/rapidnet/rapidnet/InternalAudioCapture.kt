package com.rapidnet.rapidnet

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.AudioTimestamp
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Process
import androidx.annotation.RequiresApi

/** Captures playback only. No microphone source is opened. */
@RequiresApi(Build.VERSION_CODES.Q)
class InternalAudioCapture(private val projection: MediaProjection) {
    @Volatile private var stopped = false
    private val lock = Any()
    private var record: AudioRecord? = null
    private var thread: Thread? = null

    @SuppressLint("MissingPermission") // Activity requests RECORD_AUDIO before projection consent.
    fun start() {
        thread = Thread({
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            var local: AudioRecord? = null
            try {
                val configuration = AudioPlaybackCaptureConfiguration.Builder(projection)
                    .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                    .addMatchingUsage(AudioAttributes.USAGE_GAME)
                    .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                    .build()
                val format = AudioFormat.Builder()
                    .setSampleRate(SAMPLE_RATE)
                    .setChannelMask(AudioFormat.CHANNEL_IN_STEREO)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .build()
                val minimum = AudioRecord.getMinBufferSize(SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_STEREO, AudioFormat.ENCODING_PCM_16BIT)
                check(minimum > 0) { "El celular no admite este formato de audio." }
                local = AudioRecord.Builder().setAudioFormat(format)
                    .setBufferSizeInBytes(maxOf(minimum * 2, CHUNK_BYTES * 4))
                    .setAudioPlaybackCaptureConfig(configuration).build()
                check(local.state == AudioRecord.STATE_INITIALIZED) { "Android no pudo preparar el audio interno." }
                synchronized(lock) {
                    if (!stopped) {
                        record = local
                        local.startRecording()
                    }
                }
                if (stopped) return@Thread
                CaptureBridge.audioState(true, "Audio interno activo")
                val buffer = ByteArray(CHUNK_BYTES)
                val timestamp = AudioTimestamp()
                var framesRead = 0L
                while (!stopped) {
                    val count = local.read(buffer, 0, buffer.size, AudioRecord.READ_BLOCKING)
                    if (stopped) break
                    check(count > 0) { "Se interrumpió la captura de audio ($count)." }
                    val complete = count - count % BYTES_PER_FRAME
                    if (complete == 0) continue
                    val firstFrame = framesRead
                    framesRead += complete / BYTES_PER_FRAME
                    val timeUs = if (local.getTimestamp(timestamp, AudioTimestamp.TIMEBASE_MONOTONIC) == AudioRecord.SUCCESS) {
                        timestamp.nanoTime / 1000L + (firstFrame - timestamp.framePosition) * 1_000_000L / SAMPLE_RATE
                    } else {
                        System.nanoTime() / 1000L - complete / BYTES_PER_FRAME * 1_000_000L / SAMPLE_RATE
                    }
                    CaptureBridge.audio(buffer.copyOf(complete), timeUs.coerceAtLeast(0))
                }
            } catch (error: Exception) {
                if (!stopped) CaptureBridge.audioState(false,
                    error.message ?: "No se pudo capturar el audio interno.")
            } finally {
                synchronized(lock) {
                    record = null
                    runCatching { local?.stop() }
                    local?.release()
                }
            }
        }, "RapidNetAudio").apply { start() }
    }

    fun stop() {
        stopped = true
        synchronized(lock) { runCatching { record?.stop() } }
        thread?.interrupt()
    }

    companion object {
        private const val SAMPLE_RATE = 48000
        private const val BYTES_PER_FRAME = 4 // stereo PCM16
        private const val CHUNK_BYTES = 960 * BYTES_PER_FRAME // 20 ms
    }
}
