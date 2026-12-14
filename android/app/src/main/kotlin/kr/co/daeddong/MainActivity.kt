package kr.co.daeddong

import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private val storageExecutor = Executors.newSingleThreadExecutor()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val file = AtomicFile(File(applicationContext.noBackupFilesDir, "my_toilets.json"))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "daeddong/my_toilets")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> storageExecutor.execute {
                        try {
                            val contents = try {
                                file.openRead().bufferedReader(Charsets.UTF_8).use { it.readText() }
                            } catch (error: FileNotFoundException) {
                                if (file.baseFile.exists()) throw error
                                null
                            }
                            runOnUiThread { result.success(contents) }
                        } catch (_: IOException) {
                            runOnUiThread { result.error("read_failed", null, null) }
                        }
                    }
                    "write" -> {
                        val contents = call.arguments as? String
                        if (contents == null) {
                            result.error("invalid_data", null, null)
                        } else {
                            storageExecutor.execute {
                                try {
                                    val stream = file.startWrite()
                                    try {
                                        stream.write(contents.toByteArray(Charsets.UTF_8))
                                        // AtomicFile.finishWrite logs sync/rename failures without throwing.
                                        stream.fd.sync()
                                    } catch (error: IOException) {
                                        file.failWrite(stream)
                                        throw error
                                    }
                                    file.finishWrite(stream)
                                    if (file.openRead().bufferedReader(Charsets.UTF_8).use { it.readText() } != contents) {
                                        throw IOException("Commit failed")
                                    }
                                    runOnUiThread { result.success(null) }
                                } catch (_: IOException) {
                                    runOnUiThread { result.error("write_failed", null, null) }
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
