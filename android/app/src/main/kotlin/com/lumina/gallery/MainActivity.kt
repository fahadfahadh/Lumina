package com.lumina.gallery

import android.app.WallpaperManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.lumina.gallery/system"
        private const val MAX_WALLPAPER_DIM = 4096
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setWallpaper" -> {
                    val path = call.argument<String>("path")
                    val target = call.argument<String>("target") ?: "both"
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Wallpaper image path is required", null)
                        return@setMethodCallHandler
                    }
                    setWallpaperAsync(path, target, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setWallpaperAsync(path: String, target: String, result: MethodChannel.Result) {
        ioExecutor.execute {
            var bitmap: Bitmap? = null
            try {
                val file = File(path)
                if (!file.exists()) {
                    mainHandler.post {
                        result.error("FILE_NOT_FOUND", "Image file does not exist: $path", null)
                    }
                    return@execute
                }

                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, bounds)

                var sampleSize = 1
                while ((bounds.outWidth / sampleSize) > MAX_WALLPAPER_DIM ||
                    (bounds.outHeight / sampleSize) > MAX_WALLPAPER_DIM
                ) {
                    sampleSize *= 2
                }

                val decodeOpts = BitmapFactory.Options().apply {
                    inSampleSize = sampleSize
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                }
                bitmap = BitmapFactory.decodeFile(path, decodeOpts)
                    ?: throw IllegalStateException("Failed to decode image bitmap")

                val wallpaperManager = WallpaperManager.getInstance(applicationContext)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    val flags = when (target) {
                        "home" -> WallpaperManager.FLAG_SYSTEM
                        "lock" -> WallpaperManager.FLAG_LOCK
                        else -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
                    }
                    wallpaperManager.setBitmap(bitmap, null, true, flags)
                } else {
                    wallpaperManager.setBitmap(bitmap)
                }

                mainHandler.post { result.success(true) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("WALLPAPER_ERROR", e.message ?: "Failed to set wallpaper", null)
                }
            } finally {
                bitmap?.recycle()
            }
        }
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
