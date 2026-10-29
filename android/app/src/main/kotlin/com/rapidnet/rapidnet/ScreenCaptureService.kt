package com.rapidnet.rapidnet

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.util.DisplayMetrics
import android.view.WindowManager
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

class ScreenCaptureService : Service() {
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var reader: ImageReader? = null
    private lateinit var workerThread: HandlerThread
    private lateinit var worker: Handler
    private var shortEdge = 720
    private var frameIntervalNs = 1_000_000_000L / 30
    private var quality = 78
    private var nextFrameNs = 0L
    private var lastHadViewers = false
    private var paddedBitmap: Bitmap? = null
    private var croppedBitmap: Bitmap? = null
    private var cropCanvas: Canvas? = null
    private var rowBuffer: ByteBuffer? = null
    private val jpegOutput = ByteArrayOutputStream(128 * 1024)
    private var audioCapture: InternalAudioCapture? = null
    private var width = 0
    private var height = 0
    private var started = false
    @Volatile private var shuttingDown = false

    private val callback = object : MediaProjection.Callback() {
        override fun onStop() {
            stopSelf()
        }

        override fun onCapturedContentResize(width: Int, height: Int) {
            if (!shuttingDown) resize(width, height)
        }
    }

    override fun onCreate() {
        super.onCreate()
        workerThread = HandlerThread("RapidNetCapture").apply { start() }
        worker = Handler(workerThread.looper)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (started) return START_NOT_STICKY
        started = true
        try {
            // Android 14+: foreground service must start after consent and
            // before getMediaProjection; the grant is used exactly once.
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            val grant = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra("data", Intent::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra<Intent>("data")
            } ?: throw IllegalStateException("Falta el permiso para compartir pantalla.")
            val resultCode = intent.getIntExtra("resultCode", 0)
            shortEdge = intent.getIntExtra("shortEdge", 720).coerceIn(0, 2160)
            frameIntervalNs = 1_000_000_000L / intent.getIntExtra("fps", 30).coerceIn(1, 30)
            quality = intent.getIntExtra("quality", 78).coerceIn(30, 90)
            CaptureBridge.framePending.set(false)
            CaptureBridge.audioPending.set(0)
            val captureAudio = intent.getBooleanExtra("audio", true)
            worker.post {
                if (shuttingDown) return@post
                try {
                    val manager = getSystemService(MediaProjectionManager::class.java)
                    val capture = manager.getMediaProjection(resultCode, grant)
                        ?: throw IllegalStateException("Android no entregó una sesión de captura.")
                    projection = capture
                    capture.registerCallback(callback, worker)
                    val (screenWidth, screenHeight) = screenSize()
                    val (targetWidth, targetHeight) = scaledSize(screenWidth, screenHeight)
                    width = targetWidth
                    height = targetHeight
                    val newReader = createReader(width, height)
                    reader = newReader
                    display = capture.createVirtualDisplay(
                        "RapidNet", width, height, resources.configuration.densityDpi,
                        DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                        newReader.surface, null, worker
                    )
                    CaptureBridge.running = true
                    CaptureBridge.event("started")
                    if (captureAudio && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        audioCapture = InternalAudioCapture(capture).also { it.start() }
                    } else {
                        CaptureBridge.audioState(false, if (captureAudio)
                            "El audio interno requiere Android 10 o posterior." else "Audio desactivado o sin permiso")
                    }
                } catch (error: Exception) {
                    CaptureBridge.event("error", error.message ?: "No se pudo iniciar la captura.")
                    stopSelf()
                }
            }
        } catch (error: Exception) {
            CaptureBridge.event("error", error.message ?: "No se pudo iniciar el servicio de pantalla.")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun screenSize(): Pair<Int, Int> {
        val manager = getSystemService(WindowManager::class.java)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = manager.maximumWindowMetrics.bounds
            Pair(bounds.width(), bounds.height())
        } else {
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            manager.defaultDisplay.getRealMetrics(metrics)
            Pair(metrics.widthPixels, metrics.heightPixels)
        }
    }

    private fun scaledSize(originalWidth: Int, originalHeight: Int): Pair<Int, Int> {
        return CaptureSize.forSource(originalWidth, originalHeight, shortEdge)
    }

    private fun resize(originalWidth: Int, originalHeight: Int) {
        if (originalWidth <= 0 || originalHeight <= 0 || display == null) return
        val (newWidth, newHeight) = scaledSize(originalWidth, originalHeight)
        if (newWidth == width && newHeight == height) return
        try {
            val oldReader = reader
            val newReader = createReader(newWidth, newHeight)
            display?.resize(newWidth, newHeight, resources.configuration.densityDpi)
            display?.surface = newReader.surface
            width = newWidth
            height = newHeight
            reader = newReader
            oldReader?.setOnImageAvailableListener(null, null)
            oldReader?.close()
        } catch (error: Exception) {
            CaptureBridge.event("error", error.message ?: "No se pudo ajustar la orientación.")
            stopSelf()
        }
    }

    private fun createReader(width: Int, height: Int): ImageReader =
        ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2).apply {
            setOnImageAvailableListener({ source -> encodeLatest(source) }, worker)
        }

    private fun encodeLatest(source: ImageReader) {
        if (shuttingDown) return
        val image = try { source.acquireLatestImage() } catch (_: IllegalStateException) { null } ?: return
        var ownsSlot = false
        try {
            val now = System.nanoTime()
            if (CaptureBridge.hasViewers != lastHadViewers) {
                lastHadViewers = CaptureBridge.hasViewers
                nextFrameNs = 0L
            }
            val interval = if (CaptureBridge.hasViewers) frameIntervalNs else 1_000_000_000L
            if (!CaptureBridge.running || now + 1_000_000L < nextFrameNs) return
            if (!CaptureBridge.framePending.compareAndSet(false, true)) return
            ownsSlot = true
            nextFrameNs = if (nextFrameNs == 0L || now - nextFrameNs > interval)
                now + interval else nextFrameNs + interval
            val plane = image.planes[0]
            val pixelStride = plane.pixelStride
            val paddedWidth = plane.rowStride / pixelStride
            if (paddedBitmap?.width != paddedWidth || paddedBitmap?.height != image.height ||
                croppedBitmap?.width != image.width || croppedBitmap?.height != image.height) {
                releaseBitmaps()
                paddedBitmap = Bitmap.createBitmap(paddedWidth, image.height, Bitmap.Config.ARGB_8888)
                croppedBitmap = if (paddedWidth == image.width) paddedBitmap
                    else Bitmap.createBitmap(image.width, image.height, Bitmap.Config.ARGB_8888)
                cropCanvas = if (croppedBitmap !== paddedBitmap) Canvas(croppedBitmap!!) else null
            }
            val padded = paddedBitmap!!
            val buffer = plane.buffer
            if (buffer.remaining() >= padded.byteCount) {
                padded.copyPixelsFromBuffer(buffer)
            } else {
                // Some devices omit trailing row padding in the last row.
                val complete = rowBuffer?.takeIf { it.capacity() >= padded.byteCount }
                    ?: ByteBuffer.allocate(padded.byteCount).also { rowBuffer = it }
                complete.clear()
                complete.limit(padded.byteCount)
                complete.put(buffer)
                complete.rewind()
                padded.copyPixelsFromBuffer(complete)
            }
            cropCanvas?.drawBitmap(padded, 0f, 0f, null)
            jpegOutput.reset()
            if (!croppedBitmap!!.compress(Bitmap.CompressFormat.JPEG, quality, jpegOutput)) {
                throw IllegalStateException("No se pudo comprimir la imagen.")
            }
            CaptureBridge.frame(jpegOutput.toByteArray(), now / 1000L)
            ownsSlot = false // Dart acknowledges after forwarding the frame.
        } catch (error: Exception) {
            CaptureBridge.event("error", error.message ?: "Error al capturar la pantalla.")
            stopSelf()
        } finally {
            if (ownsSlot) CaptureBridge.framePending.set(false)
            image.close()
        }
    }

    private fun releaseBitmaps() {
        rowBuffer = null
        cropCanvas = null
        if (croppedBitmap !== paddedBitmap) croppedBitmap?.recycle()
        paddedBitmap?.recycle()
        croppedBitmap = null
        paddedBitmap = null
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // API 34+ uses the captured-content callback, which also supports a
        // single selected app. Older versions follow display rotation.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            worker.post {
                if (!shuttingDown) {
                    val (w, h) = screenSize()
                    resize(w, h)
                }
            }
        }
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Transmisión de pantalla", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, ScreenCaptureService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder.setContentTitle("RapidNet está compartiendo tu pantalla")
            .setContentText("Transmisión por tu red local · Toca Detener para terminar")
            .setSmallIcon(R.drawable.ic_cast_notification)
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "Detener", stop).build())
            .build()
    }

    override fun onDestroy() {
        shuttingDown = true
        CaptureBridge.running = false
        CaptureBridge.hasViewers = false
        CaptureBridge.framePending.set(false)
        CaptureBridge.audioPending.set(0)
        audioCapture?.stop()
        audioCapture = null
        worker.post {
            audioCapture?.stop()
            audioCapture = null
            releaseBitmaps()
            display?.release()
            display = null
            reader?.setOnImageAvailableListener(null, null)
            reader?.close()
            reader = null
            projection?.unregisterCallback(callback)
            projection?.stop()
            projection = null
            workerThread.quitSafely()
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        CaptureBridge.event("stopped")
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val CHANNEL_ID = "rapidnet_cast"
        private const val NOTIFICATION_ID = 8787
        private const val ACTION_STOP = "com.rapidnet.rapidnet.STOP"
    }
}
