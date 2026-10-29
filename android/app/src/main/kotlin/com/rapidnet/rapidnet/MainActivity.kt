package com.rapidnet.rapidnet

import android.app.Activity
import android.content.Intent
import android.Manifest
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingStart: MethodChannel.Result? = null
    private var captureOptions = mapOf<String, Int>()
    private var requestedAudio = true

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "rapidnet/frames")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    CaptureBridge.sink = events
                }

                override fun onCancel(arguments: Any?) {
                    CaptureBridge.sink = null
                    stopService(Intent(this@MainActivity, ScreenCaptureService::class.java))
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rapidnet/capture")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        if (pendingStart != null || CaptureBridge.running) {
                            result.error("BUSY", "Ya hay una captura en curso.", null)
                        } else {
                            captureOptions = mapOf(
                                "shortEdge" to (call.argument<Int>("shortEdge") ?: 720).coerceIn(0, 2160),
                                "fps" to (call.argument<Int>("fps") ?: 30).coerceIn(1, 30),
                                "quality" to (call.argument<Int>("quality") ?: 78).coerceIn(30, 90)
                            )
                            requestedAudio = call.argument<Boolean>("audio") ?: true
                            pendingStart = result
                            try {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
                                } else {
                                    launchConsent()
                                }
                            } catch (error: Exception) {
                                pendingStart = null
                                result.error("CAPTURE", error.message, null)
                            }
                        }
                    }
                    "stop" -> {
                        stopService(Intent(this, ScreenCaptureService::class.java))
                        pendingStart?.success(false)
                        pendingStart = null
                        result.success(null)
                    }
                    "ack" -> {
                        CaptureBridge.framePending.set(false)
                        result.success(null)
                    }
                    "ackAudio" -> {
                        CaptureBridge.audioPending.updateAndGet { (it - 1).coerceAtLeast(0) }
                        result.success(null)
                    }
                    "viewers" -> {
                        CaptureBridge.hasViewers = call.argument<Boolean>("enabled") ?: false
                        result.success(null)
                    }
                    "hotspotSettings" -> {
                        try {
                            startActivity(Intent("android.settings.TETHER_SETTINGS"))
                            result.success(null)
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS))
                                result.success(null)
                            } catch (error: Exception) {
                                result.error("SETTINGS", error.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchConsent() {
        if (pendingStart == null) return
        if (requestedAudio && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), AUDIO_REQUEST)
            return
        }
        launchCaptureConsent()
    }

    private fun launchCaptureConsent() {
        if (pendingStart == null) return
        try {
            val manager = getSystemService(MediaProjectionManager::class.java)
            @Suppress("DEPRECATION")
            startActivityForResult(manager.createScreenCaptureIntent(), CAPTURE_REQUEST)
        } catch (error: Exception) {
            pendingStart?.error("CAPTURE", error.message, null)
            pendingStart = null
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        // Notification permission is optional; screen capture has its own consent.
        if (requestCode == NOTIFICATION_REQUEST) launchConsent()
        if (requestCode == AUDIO_REQUEST) {
            if (grantResults.firstOrNull() != PackageManager.PERMISSION_GRANTED) {
                requestedAudio = false
                CaptureBridge.audioState(false, "Sin permiso de audio. Puedes activarlo en Ajustes > Permisos.")
            }
            launchCaptureConsent()
        }
    }

    @Deprecated("Activity result bridge for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != CAPTURE_REQUEST) return
        val result = pendingStart ?: return
        pendingStart = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(false)
            return
        }
        val service = Intent(this, ScreenCaptureService::class.java)
            .putExtra("resultCode", resultCode)
            .putExtra("data", data)
            .putExtra("audio", requestedAudio)
        captureOptions.forEach { (key, value) -> service.putExtra(key, value) }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(service)
            } else {
                startService(service)
            }
            result.success(true)
        } catch (error: Exception) {
            result.error("CAPTURE", error.message, null)
        }
    }

    override fun onDestroy() {
        pendingStart?.success(false)
        pendingStart = null
        if (!isChangingConfigurations) {
            stopService(Intent(this, ScreenCaptureService::class.java))
            CaptureBridge.sink = null
        }
        super.onDestroy()
    }

    companion object {
        private const val CAPTURE_REQUEST = 8421
        private const val NOTIFICATION_REQUEST = 8422
        private const val AUDIO_REQUEST = 8423
    }
}
