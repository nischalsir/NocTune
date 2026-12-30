package com.nischalpandey.noctune

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * A folder of the user's own covers. "pick" has Android ask for one and keeps the access to read
 * it, "list" names what is in it or in a folder of it, "stat" tells a file's name, size and age,
 * and "copy" puts a file in the cache for the app to open and then delete.
 */
class ArtworkFolderChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val context = activity.applicationContext
    private val resolver = context.contentResolver
    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(result)
            "list" -> run(result) { list(uri(call)) }
            "stat" -> run(result) { stat(uri(call)) }
            "copy" -> run(result) { copy(uri(call)) }
            else -> result.notImplemented()
        }
    }

    private fun uri(call: MethodCall): Uri = Uri.parse(call.argument<String>("uri")!!)

    private fun run(result: MethodChannel.Result, work: () -> Any?) = worker.execute {
        try {
            val found = work()
            main.post { result.success(found) }
        } catch (e: Exception) {
            main.post { result.error("folder_unavailable", e.message, null) }
        }
    }

    private fun pick(result: MethodChannel.Result) {
        if (pending != null) {
            return result.error("busy", "Another question is still waiting for an answer.", null)
        }
        try {
            pending = result
            activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), REQUEST)
        } catch (e: Exception) {
            pending = null
            result.error("no_picker", e.message, null)
        }
    }

    /** The user's answer. True when it was this channel's question. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        run(result) {
            resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            mapOf("folder" to uri.toString(), "name" to (stat(document(uri))["name"] ?: ""))
        }
        return true
    }

    /** [uri] itself, or the folder at the top of it when it is a whole tree. */
    private fun document(uri: Uri): Uri =
        if (DocumentsContract.isDocumentUri(context, uri)) uri
        else DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))

    private fun list(folder: Uri): List<Map<String, Any>> {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            folder, DocumentsContract.getDocumentId(document(folder)),
        )
        val found = mutableListOf<Map<String, Any>>()
        val rows = resolver.query(
            children,
            arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE),
            null, null, null,
        ) ?: error("The folder can't be opened.")
        rows.use {
            while (it.moveToNext()) {
                found += mapOf(
                    "name" to (it.getString(1) ?: continue),
                    "uri" to DocumentsContract.buildDocumentUriUsingTree(folder, it.getString(0)).toString(),
                    "folder" to (it.getString(2) == Document.MIME_TYPE_DIR),
                )
            }
        }
        return found
    }

    /** What is known of the file at [uri], also of a song in the phone's media library. */
    private fun stat(uri: Uri): Map<String, Any?> = resolver.query(uri, null, null, null, null)?.use {
        if (!it.moveToFirst()) return@use null
        fun column(name: String) = it.getColumnIndex(name).takeIf { at -> at >= 0 && !it.isNull(at) }
        mapOf(
            "name" to column(Document.COLUMN_DISPLAY_NAME)?.let(it::getString),
            "size" to column(Document.COLUMN_SIZE)?.let(it::getLong),
            "modified" to column(Document.COLUMN_LAST_MODIFIED)?.let(it::getLong),
        )
    } ?: error("The file is gone.")

    private fun copy(uri: Uri): String {
        val file = File.createTempFile("artwork-", ".tmp", context.cacheDir)
        try {
            (resolver.openInputStream(uri) ?: error("The file can't be opened.")).use { input ->
                file.outputStream().use { input.copyTo(it) }
            }
        } catch (e: Exception) {
            file.delete()
            throw e
        }
        return file.path
    }

    private companion object {
        const val REQUEST = 0x4E43
    }
}
