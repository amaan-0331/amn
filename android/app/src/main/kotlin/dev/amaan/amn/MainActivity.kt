package dev.amaan.amn

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    /** A widget tap can open a page directly; see PrayerWidget.EXTRA_ROUTE in amn_widgets. */
    override fun getInitialRoute(): String? = intent.getStringExtra("dev.amaan.amn.ROUTE") ?: super.getInitialRoute()

    private var pending: MethodChannel.Result? = null
    private var updater: AppUpdater? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updater = AppUpdater(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "amn/backup").setMethodCallHandler { call, result ->
            when (call.method) {
                "create" -> pick(result, CREATE) {
                    Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/zip")
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                }
                "open" -> pick(result, OPEN) {
                    Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("*/*")
                        .putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf("application/zip", "application/x-zip-compressed", "application/octet-stream"),
                        )
                }
                "write" -> background(result) {
                    val uri = Uri.parse(call.argument<String>("uri"))
                    val file = File(call.argument<String>("path")!!)
                    // "wt" truncates; some document providers only take "w".
                    val out = try {
                        contentResolver.openOutputStream(uri, "wt")
                    } catch (e: Exception) {
                        contentResolver.openOutputStream(uri, "w")
                    } ?: throw IllegalStateException("The backup file can't be opened")
                    out.use { o -> file.inputStream().use { it.copyTo(o) } }
                    null
                }
                "read" -> background(result) {
                    val uri = Uri.parse(call.argument<String>("uri"))
                    val file = File(call.argument<String>("path")!!)
                    val input = contentResolver.openInputStream(uri) ?: throw IllegalStateException("The file can't be opened")
                    input.use { i -> file.outputStream().use { i.copyTo(it) } }
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        updater?.dispose()
        updater = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun pick(result: MethodChannel.Result, code: Int, intent: () -> Intent) {
        pending?.success(null)
        pending = result
        try {
            startActivityForResult(intent(), code)
        } catch (e: Exception) {
            pending = null
            result.error("no_picker", "No file picker on this phone", null)
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("io", e.message ?: e.toString(), null) }
            }
        }.start()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != CREATE && requestCode != OPEN) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        // Keep access across restarts, so later backups can write without asking.
        try {
            val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                (if (requestCode == CREATE) Intent.FLAG_GRANT_WRITE_URI_PERMISSION else 0)
            contentResolver.takePersistableUriPermission(uri, flags)
        } catch (_: SecurityException) {
        }
        var name: String? = null
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) name = it.getString(0)
            }
        } catch (_: Exception) {
        }
        result.success(mapOf("uri" to uri.toString(), "name" to name))
    }

    private companion object {
        const val CREATE = 4101
        const val OPEN = 4102
    }
}
