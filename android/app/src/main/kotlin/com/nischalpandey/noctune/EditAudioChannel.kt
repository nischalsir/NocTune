package com.nischalpandey.noctune

import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Puts files the app has made into shared storage. "ask" has Android ask the user whether NocTune
 * may change some songs, "replace" then gives one of them new contents, and "add" saves a new song
 * in Music/NocTune. "discard" removes a song it may change, once it has been copied elsewhere.
 */
class EditAudioChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val resolver = activity.applicationContext.contentResolver
    private var pending: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ask" -> ask(call.argument<List<String>>("paths")!!, call.argument<Boolean>("skipUnlisted") == true, result)
            "discard" -> run(result) { discard(call.argument<String>("path")!!) }
            "replace" -> run(result) {
                replace(call.argument<String>("path")!!, File(call.argument<String>("from")!!))
            }
            "add" -> run(result) {
                add(
                    File(call.argument<String>("from")!!),
                    call.argument<String>("name")!!,
                    call.argument<String>("mime")!!,
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun run(result: MethodChannel.Result, work: () -> Any?) = worker.execute {
        try {
            val found = work()
            main.post { result.success(found) }
        } catch (e: Exception) {
            main.post { result.error("edit_failed", e.message, null) }
        }
    }

    /** Songs the phone doesn't list can't be asked about: with [skipUnlisted] the others still are. */
    private fun ask(paths: List<String>, skipUnlisted: Boolean, result: MethodChannel.Result) {
        // Asking to change shared files came with Android 11.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return result.error("unsupported", "Changing songs needs Android 11 or later.", null)
        }
        if (pending != null) {
            return result.error("busy", "Another question is still waiting for an answer.", null)
        }
        try {
            val found = paths.associateWith(::indexed)
            val missing = found.filterValues { it == null }.keys
            if (missing.isNotEmpty() && (!skipUnlisted || missing.size == found.size)) {
                return result.error("not_found", "The phone no longer lists ${File(missing.first()).name}.", null)
            }
            val uris = found.values.filterNotNull()
            val question = MediaStore.createWriteRequest(resolver, uris)
            pending = result
            activity.startIntentSenderForResult(question.intentSender, REQUEST, null, 0, 0, 0)
        } catch (e: Exception) {
            pending = null
            result.error("edit_failed", e.message, null)
        }
    }

    /** The user's answer. True when it was this channel's question. */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST) return false
        pending?.success(resultCode == Activity.RESULT_OK)
        pending = null
        return true
    }

    private fun collection(): Uri =
        MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)

    /** Where Android's music index keeps the file at [path], if it does. */
    private fun indexed(path: String): Uri? = resolver.query(
        collection(),
        arrayOf(MediaStore.Audio.Media._ID),
        "${MediaStore.Audio.Media.DATA} = ?",
        arrayOf(path),
        null,
    )?.use {
        if (it.moveToFirst()) ContentUris.withAppendedId(collection(), it.getLong(0)) else null
    }

    private fun discard(path: String): Any? {
        val uri = indexed(path) ?: error("The phone no longer lists this file.")
        check(resolver.delete(uri, null, null) > 0) { "The file can't be moved." }
        return null
    }

    private fun replace(path: String, from: File): Any? {
        val uri = indexed(path) ?: error("The phone no longer lists this file.")
        // Opened without emptying it: a refusal leaves the song as it was.
        val target = resolver.openFileDescriptor(uri, "rw") ?: error("The file can't be opened.")
        target.use {
            FileInputStream(from).channel.use { source ->
                FileOutputStream(it.fileDescriptor).channel.use { out ->
                    copy(source, out)
                    out.truncate(source.size())
                    out.force(true)
                    check(out.size() == source.size()) { "The file wasn't written whole." }
                }
            }
        }
        scan(path)
        return null
    }

    private fun copy(source: java.nio.channels.FileChannel, out: java.nio.channels.FileChannel) {
        out.position(0)
        var at = 0L
        while (at < source.size()) {
            val moved = source.transferTo(at, source.size() - at, out)
            check(moved > 0) { "The file wasn't written whole." }
            at += moved
        }
    }

    private fun add(from: File, name: String, mime: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            error("Saving songs needs Android 10 or later.")
        }
        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, name)
            put(MediaStore.Audio.Media.MIME_TYPE, mime)
            put(MediaStore.Audio.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MUSIC}/NocTune")
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }
        val uri = resolver.insert(
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values,
        ) ?: error("The file can't be saved.")
        try {
            resolver.openFileDescriptor(uri, "rw")!!.use {
                FileInputStream(from).channel.use { source ->
                    FileOutputStream(it.fileDescriptor).channel.use { out -> copy(source, out) }
                }
            }
            values.clear()
            values.put(MediaStore.Audio.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        val path = resolver.query(
            uri, arrayOf(MediaStore.Audio.Media.DATA), null, null, null,
        )!!.use { it.moveToFirst(); it.getString(0) }
        scan(path)
        return path
    }

    /** Has Android's index read the file again, and waits for that. */
    private fun scan(path: String) {
        val done = java.util.concurrent.CountDownLatch(1)
        MediaScannerConnection.scanFile(activity.applicationContext, arrayOf(path), null) { _, _ ->
            done.countDown()
        }
        done.await(10, java.util.concurrent.TimeUnit.SECONDS)
    }

    private companion object {
        const val REQUEST = 0x4E57
    }
}
