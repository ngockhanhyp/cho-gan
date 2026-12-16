package com.passy.app

import android.graphics.Bitmap
import android.media.MediaDataSource
import android.media.MediaMetadataRetriever
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread
import kotlin.math.min

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "passy/video")
            .setMethodCallHandler { call, result ->
                if (call.method != "poster") {
                    result.notImplemented()
                } else {
                    val bytes = call.arguments as ByteArray
                    thread(name = "Passy video cover") {
                        val jpeg = runCatching { poster(bytes) }.getOrNull()
                        runOnUiThread { result.success(jpeg) }
                    }
                }
            }
    }

    // Work from the selected bytes without making a second copy on disk.
    private fun poster(bytes: ByteArray): ByteArray? {
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(object : MediaDataSource() {
                override fun getSize() = bytes.size.toLong()
                override fun close() {}
                override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
                    if (position < 0 || position >= bytes.size) return -1
                    val start = position.toInt()
                    val count = min(size, bytes.size - start)
                    bytes.copyInto(buffer, offset, start, start + count)
                    return count
                }
            })
            val option = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            val frame = if (Build.VERSION.SDK_INT >= 27) {
                reader.getScaledFrameAtTime(0L, option, 1600, 1600)
            } else {
                reader.getFrameAtTime(0L, option)
            } ?: return null
            try {
                val output = ByteArrayOutputStream()
                if (!frame.compress(Bitmap.CompressFormat.JPEG, 85, output)) return null
                return if (output.size() <= 5 * 1024 * 1024) output.toByteArray() else null
            } finally {
                frame.recycle()
            }
        } finally {
            reader.release()
        }
    }
}
