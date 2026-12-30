package com.novaturients.pdfhawk

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    private data class PendingSave(
        val file: File, val length: Long, val result: MethodChannel.Result
    )
    private var pendingSave: PendingSave? = null
    private var documentsChannel: MethodChannel? = null
    private val saveRequest = 42117

    private val CHANNEL = "com.novaturients.pdfhawk/intent"
    private var methodChannel: MethodChannel? = null
    private var initialPdfPath: String? = null
    private var recoveryChannel: MethodChannel? = null
    private val documentIo = Executors.newSingleThreadExecutor()
    private var loadingInitial = false
    private var initialResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        documentsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "com.novaturients.pdfhawk/documents"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "savePdf") {
                    result.notImplemented()
                } else if (pendingSave != null) {
                    result.error("busy", "A save is already in progress", null)
                } else {
                    try {
                        val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                        require(file.parentFile?.parentFile == cacheDir.canonicalFile &&
                            file.parentFile?.name?.startsWith("hawk-export-") == true &&
                            file.name == "export.pdf")
                        val length = requireNotNull(call.argument<Number>("length")).toLong()
                        require(length > 0 && file.length() == length)
                        val picker = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/pdf"
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "export.pdf")
                        }
                        pendingSave = PendingSave(file, length, result)
                        startActivityForResult(picker, saveRequest)
                    } catch (e: Exception) {
                        pendingSave = null
                        result.error("save", "Could not start PDF save", null)
                    }
                }
            }
        }
        val recovery = WriterRecoveryStore(File(noBackupFilesDir, "writer-recovery"))
        recoveryChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "com.novaturients.pdfhawk/recovery"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                documentIo.execute {
                    try {
                        result.success(recovery.handle(call))
                    } catch (e: Exception) {
                        result.error("recovery", "Could not access the recovery draft", null)
                    }
                }
            }
        }
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialPdfPath") {
                if (loadingInitial && initialResult == null) {
                    initialResult = result
                } else {
                    result.success(initialPdfPath)
                    initialPdfPath = null
                }
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent, isInitial = true)
        documentIo.execute {
            val cutoff = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(7)
            for (folder in listOf("opened_pdfs", "pdfhawk_previews")) {
                File(cacheDir, folder).listFiles()?.forEach { file ->
                    if (file.isFile && file.extension.equals("pdf", true) &&
                        file.lastModified() in 1L until cutoff) {
                        file.delete()
                    }
                }
            }
        }
    }

    @Deprecated("FlutterActivity dispatches plugin results through this callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != saveRequest || pendingSave == null) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val save = pendingSave ?: return
        pendingSave = null
        val uri = data?.data
        if (resultCode == Activity.RESULT_CANCELED) {
            save.result.success(false)
            return
        }
        if (resultCode != Activity.RESULT_OK || uri == null || uri.scheme != "content") {
            save.result.error("save", "No destination was returned", null)
            return
        }
        documentIo.execute {
            try {
                save.file.inputStream().use { input ->
                    checkNotNull(contentResolver.openOutputStream(uri, "wt")).use { output ->
                        check(input.copyTo(output, 65536) == save.length)
                        output.flush()
                    }
                }
                // Reopen the actual URI after close. Some providers accept a
                // write and only surface failures once the stream closes.
                checkNotNull(contentResolver.openInputStream(uri)).buffered().use { actual ->
                    save.file.inputStream().use { expected ->
                        val a = ByteArray(65536)
                        val b = ByteArray(a.size)
                        var total = 0L
                        while (true) {
                            val n = expected.read(a)
                            if (n == -1) break
                            var read = 0
                            while (read < n) {
                                val count = actual.read(b, read, n - read)
                                check(count > 0)
                                read += count
                            }
                            for (i in 0 until n) check(a[i] == b[i])
                            total += n
                        }
                        check(total == save.length && actual.read() == -1)
                    }
                }
                save.result.success(true)
            } catch (e: Exception) {
                save.result.error("save", "Could not verify PDF at the selected location", null)
            }
        }
    }

    override fun onDestroy() {
        documentsChannel?.setMethodCallHandler(null)
        documentsChannel = null
        pendingSave?.result?.success(false)
        pendingSave = null
        recoveryChannel?.setMethodCallHandler(null)
        recoveryChannel = null
        documentIo.shutdownNow()
        initialResult?.success(null)
        initialResult = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent, isInitial = false)
    }

    private fun handleIntent(intent: Intent?, isInitial: Boolean) {
        if (intent == null) return
        val action = intent.action

        var targetUri: Uri? = null

        if (Intent.ACTION_VIEW == action) {
            targetUri = intent.data ?: if (intent.clipData != null && intent.clipData!!.itemCount > 0) {
                intent.clipData!!.getItemAt(0).uri
            } else null
        } else if (Intent.ACTION_SEND == action) {
            @Suppress("DEPRECATION")
            targetUri = (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
                ?: if (intent.clipData != null && intent.clipData!!.itemCount > 0) {
                    intent.clipData!!.getItemAt(0).uri
                } else null
        }

        val uri = targetUri ?: return
        if (isInitial) loadingInitial = true
        documentIo.execute {
            val path = resolveAndCacheUri(uri)
            runOnUiThread {
                if (isDestroyed) return@runOnUiThread
                if (isInitial) {
                    loadingInitial = false
                    val waiting = initialResult
                    initialResult = null
                    if (waiting != null) waiting.success(path) else initialPdfPath = path
                } else if (path != null) {
                    methodChannel?.invokeMethod("onPdfOpened", path)
                }
            }
        }
    }

    private fun resolveAndCacheUri(uri: Uri): String? {
        return try {
            if (uri.scheme == "file") {
                val file = uri.path?.let { File(it) }
                if (file != null && file.exists()) {
                    return file.absolutePath
                }
            }

            var fileName = "opened_document.pdf"
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (nameIndex != -1 && cursor.moveToFirst()) {
                    val name = cursor.getString(nameIndex)
                    if (!name.isNullOrBlank()) {
                        fileName = File(name).name.take(120)
                    }
                }
            }

            if (!fileName.lowercase().endsWith(".pdf")) {
                fileName += ".pdf"
            }

            val cacheFolder = File(cacheDir, "opened_pdfs")
            if (!cacheFolder.exists()) {
                cacheFolder.mkdirs()
            }

            val outputFile = File.createTempFile("open_", "_$fileName", cacheFolder)
            var complete = false
            try {
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outputFile).use { output ->
                        input.copyTo(output, bufferSize = 65536)
                    }
                }
                complete = outputFile.length() > 0
                if (complete) outputFile.absolutePath else null
            } finally {
                if (!complete) outputFile.delete()
            }
        } catch (e: Exception) {
            e.printStackTrace()
            null
        }
    }
}
