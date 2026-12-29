package com.nischalpandey.noctune

import android.content.Context
import android.os.Environment
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Bridges Flutter's `noctune/extensions` channel to [MornyeExtensionRuntime]
 * on a background executor so JavaScript execution and network/file I/O never
 * block the UI thread.
 */
class ExtensionChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val runtime by lazy { MornyeExtensionRuntime(context.applicationContext) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        executor.execute {
            try {
                val response: Any? = when (call.method) {
                    "init" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val musicDir = args["musicDir"] as? String ?: ""
                        runtime.init(musicDir)
                        runtime.autoDiscoverDeviceExtensions()
                        runtime.listExtensions()
                    }
                    "list" -> runtime.listExtensions()
                    "discoverDeviceExtensions" -> {
                        runtime.autoDiscoverDeviceExtensions()
                        runtime.listExtensions()
                    }
                    "installFile" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val path = args["path"] as? String
                            ?: throw IllegalArgumentException("Missing extension package path")
                        runtime.installPackage(File(path))
                        runtime.listExtensions()
                    }
                    "installFromUrl" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val url = args["url"] as? String
                            ?: throw IllegalArgumentException("Missing extension URL")
                        runtime.installFromUrl(url)
                        runtime.listExtensions()
                    }
                    "setEnabled" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val id = args["id"] as? String ?: ""
                        val enabled = args["enabled"] as? Boolean ?: false
                        runtime.setEnabled(id, enabled)
                        runtime.listExtensions()
                    }
                    "remove" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val id = args["id"] as? String ?: ""
                        runtime.removeExtension(id)
                        runtime.listExtensions()
                    }
                    "getSettings" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val id = args["id"] as? String ?: ""
                        runtime.getExtensionSettings(id)
                    }
                    "updateSettings" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val id = args["id"] as? String ?: ""
                        @Suppress("UNCHECKED_CAST")
                        val values = args["settings"] as? Map<String, Any?> ?: emptyMap()
                        runtime.updateExtensionSettings(id, values)
                        runtime.listExtensions()
                    }
                    "setPriority" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        @Suppress("UNCHECKED_CAST")
                        val ids = (args["ids"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
                        runtime.setPriorityOrder(ids)
                        runtime.listExtensions()
                    }
                    "checkUpdates" -> {
                        runtime.checkExtensionUpdates()
                        runtime.listExtensions()
                    }
                    "updateFromRegistry" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val id = args["id"] as? String
                        runtime.updateExtensionsFromRegistry(id)
                        runtime.listExtensions()
                    }
                    "setRepositoryExtensions" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        runtime.setRepositoryExtensions(
                            (args["extensions"] as? List<*>)?.filterIsInstance<Map<*, *>>() ?: emptyList()
                        )
                        runtime.listExtensions()
                    }
                    "pendingVerification" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        runtime.pendingVerification(args["extensionId"] as? String)
                    }
                    "completeGrant" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val id = args["extensionId"] as? String ?: ""
                        val grant = args["grant"] as? String ?: ""
                        runtime.completeGrant(id, grant)
                    }
                    "clearSession" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val id = args["extensionId"] as? String ?: ""
                        runtime.clearSession(id)
                    }
                    "search" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val query = args["query"] as? String ?: ""
                        val limit = (args["limit"] as? Number)?.toInt() ?: 50
                        val filter = args["filter"] as? String
                        val providerId = args["providerId"] as? String
                        runtime.search(query, limit, filter, providerId)
                    }
                    "getAlbum" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val providerId = args["providerId"] as? String ?: ""
                        val albumId = args["albumId"] as? String ?: ""
                        runtime.getAlbum(providerId, albumId)
                    }
                    "getPlaylist" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val providerId = args["providerId"] as? String ?: ""
                        val playlistId = args["playlistId"] as? String ?: ""
                        runtime.getPlaylist(providerId, playlistId)
                    }
                    "browseFeed" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        runtime.browseFeed(args["providerId"] as? String ?: "")
                    }
                    "getRelatedTracks" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val providerId = args["providerId"] as? String ?: ""
                        val seeds = (args["seeds"] as? List<*>)?.filterIsInstance<Map<*, *>>() ?: emptyList()
                        val limit = (args["limit"] as? Number)?.toInt() ?: 25
                        runtime.getRelatedTracks(providerId, seeds, limit)
                    }
                    "getArtist" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val providerId = args["providerId"] as? String ?: ""
                        val artistId = args["artistId"] as? String ?: ""
                        runtime.getArtist(providerId, artistId)
                    }
                    "handleUrl" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val url = args["url"] as? String ?: ""
                        runtime.handleUrl(url)
                    }
                    "download" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        @Suppress("UNCHECKED_CAST")
                        val track = args["track"] as? Map<String, Any?> ?: emptyMap()
                        val musicDir = args["musicDir"] as? String
                        val providerId = args["providerId"] as? String
                        val quality = args["quality"] as? String
                        runtime.downloadTrack(track, musicDir, providerId, quality)
                    }
                    "resolveStream" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        @Suppress("UNCHECKED_CAST")
                        val track = args["track"] as? Map<String, Any?> ?: emptyMap()
                        val musicDir = args["musicDir"] as? String
                        runtime.resolveStream(track, musicDir)
                    }
                    "fetchLyrics" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        val title = args["title"] as? String ?: ""
                        val artist = args["artist"] as? String ?: ""
                        val album = args["album"] as? String ?: ""
                        val durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L
                        runtime.fetchLyrics(title, artist, album, durationMs)
                    }
                    "getHomeFeed" -> {
                        val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        @Suppress("UNCHECKED_CAST")
                        val seedArtists = (args["seedArtists"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
                        @Suppress("UNCHECKED_CAST")
                        val seedTracks = (args["seedTracks"] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
                        val providerId = args["providerId"] as? String
                        val chipParams = args["chipParams"] as? String
                        runtime.getHomeFeed(seedArtists, seedTracks, providerId, chipParams)
                    }
                    else -> {
                        mainHandler.post { result.notImplemented() }
                        return@execute
                    }
                }
                mainHandler.post { result.success(response) }
            } catch (e: Throwable) {
                mainHandler.post {
                    val msg = e.message ?: e.toString()
                    val code = if (msg.startsWith("VERIFY_REQUIRED")) "VERIFY_REQUIRED" else "extension_error"
                    result.error(code, msg.removePrefix("VERIFY_REQUIRED: ").trim(), null)
                }
            }
        }
    }
}
