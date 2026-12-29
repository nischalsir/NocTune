package com.nischalpandey.noctune

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * A folder the user chose for automatic backups. "pick" has Android ask for one and keeps the
 * access, "list" names its files, "put" saves a new file in it and "delete" removes one by name.
 */
class BackupFolderChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val resolver = activity.applicationContext.contentResolver
    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(result)
            "list" -> run(result) { files(folder(call)).map { it.first } }
            "put" -> run(result) {
                put(folder(call), call.argument<String>("name")!!, call.argument<ByteArray>("bytes")!!)
            }
            "delete" -> run(result) {
                val name = call.argument<String>("name")!!
                files(folder(call)).filter { it.first == name }
                    .forEach { DocumentsContract.deleteDocument(resolver, it.second) }
            }
            else -> result.notImplemented()
        }
    }

    private fun folder(call: MethodCall): Uri = Uri.parse(call.argument<String>("folder")!!)

    private fun run(result: MethodChannel.Result, work: () -> Any?) = worker.execute {
        try {
            val found = work()
            main.post { result.success(if (found is Unit) null else found) }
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
            resolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            mapOf("folder" to uri.toString(), "name" to name(uri))
        }
        return true
    }

    private fun document(tree: Uri): Uri = DocumentsContract.buildDocumentUriUsingTree(
        tree, DocumentsContract.getTreeDocumentId(tree),
    )

    private fun name(tree: Uri): String = resolver.query(
        document(tree),
        arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
        null, null, null,
    )?.use { if (it.moveToFirst()) it.getString(0) else null } ?: ""

    /** The files directly in [tree]: their names and where they are. */
    private fun files(tree: Uri): List<Pair<String, Uri>> {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree, DocumentsContract.getTreeDocumentId(tree),
        )
        val found = mutableListOf<Pair<String, Uri>>()
        val rows = resolver.query(
            children,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
            ),
            null, null, null,
        ) ?: error("The folder can't be opened.")
        rows.use {
            while (it.moveToNext()) {
                if (it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) continue
                found += (it.getString(1) ?: continue) to
                    DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0))
            }
        }
        return found
    }

    private fun put(tree: Uri, name: String, bytes: ByteArray) {
        val file = DocumentsContract.createDocument(
            resolver, document(tree), "application/json", name,
        ) ?: error("The file can't be saved.")
        try {
            (resolver.openOutputStream(file) ?: error("The file can't be opened."))
                .use { it.write(bytes) }
        } catch (e: Exception) {
            // Half a backup never stays under a backup's name.
            runCatching { DocumentsContract.deleteDocument(resolver, file) }
            throw e
        }
    }

    private companion object {
        const val REQUEST = 0x4E42
    }
}
