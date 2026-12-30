package com.nischalpandey.noctune

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Reports how much memory this device has and whether it is 64-bit, which
 * decides how elaborate the navigation bar's glass effect is allowed to be.
 */
class DeviceProfileChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "memory" -> {
                val manager =
                    context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val info = ActivityManager.MemoryInfo().also(manager::getMemoryInfo)
                result.success(
                    mapOf(
                        "lowRam" to manager.isLowRamDevice,
                        "totalMb" to (info.totalMem / (1024L * 1024L)).toInt(),
                        "has64Bit" to Build.SUPPORTED_64_BIT_ABIS.isNotEmpty(),
                    ),
                )
            }
            "wallpaperColors" ->
                result.success(mapOf("light" to roles("light"), "dark" to roles("dark")))
            else -> result.notImplemented()
        }
    }

    /**
     * The colours Android makes from the wallpaper, by Material role. It names them by
     * role from version 14 on, and a role a version doesn't know yet is left out.
     */
    private fun roles(brightness: String): Map<String, Int> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return emptyMap()
        val found = mutableMapOf<String, Int>()
        for (role in ROLES) {
            val id =
                context.resources.getIdentifier("system_${role}_$brightness", "color", "android")
            if (id != 0) found[role] = context.getColor(id)
        }
        return found
    }

    private companion object {
        val ROLES =
            listOf("primary", "secondary", "tertiary", "error").flatMap {
                listOf(it, "on_$it", "${it}_container", "on_${it}_container")
            } +
                listOf(
                    "surface",
                    "on_surface",
                    "on_surface_variant",
                    "surface_bright",
                    "surface_dim",
                    "surface_container_lowest",
                    "surface_container_low",
                    "surface_container",
                    "surface_container_high",
                    "surface_container_highest",
                    "outline",
                    "outline_variant",
                )
    }
}
