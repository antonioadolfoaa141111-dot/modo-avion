package com.modoavion.modo_avion

import android.app.AppOpsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.modoavion/blocker"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledApps" -> {
                    result.success(getInstalledApps())
                }
                "checkPermissions" -> {
                    val map = mapOf(
                        "usage" to hasUsageStatsPermission(),
                        "overlay" to hasOverlayPermission()
                    )
                    result.success(map)
                }
                "requestUsagePermission" -> {
                    startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                    result.success(true)
                }
                "requestOverlayPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        )
                        startActivity(intent)
                    }
                    result.success(true)
                }
                "startFlight" -> {
                    val args = call.arguments as? Map<*, *>
                    val rawApps = args?.get("blockedApps") as? List<*>
                    val apps = ArrayList<String>()
                    if (rawApps != null) {
                        for (item in rawApps) {
                            if (item is String) {
                                apps.add(item)
                            }
                        }
                    }
                    val durationMillis = (args?.get("durationMillis") as? Number)?.toLong() ?: 900000L
                    val route = args?.get("route") as? String ?: "En vuelo"
                    val weather = args?.get("weather") as? String ?: "despejado"

                    val serviceIntent = Intent(this, FlightMonitorService::class.java).apply {
                        putStringArrayListExtra("blockedApps", apps)
                        putExtra("durationMillis", durationMillis)
                        putExtra("route", route)
                        putExtra("weather", weather)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(serviceIntent)
                    } else {
                        startService(serviceIntent)
                    }
                    result.success(true)
                }
                "stopFlight" -> {
                    val stopIntent = Intent(this, FlightMonitorService::class.java).apply {
                        action = "STOP"
                    }
                    startService(stopIntent)
                    result.success(true)
                }
                "getFlightState" -> {
                    val remaining = (FlightMonitorService.endTimeMillis - System.currentTimeMillis()).coerceAtLeast(0L)
                    val active = FlightMonitorService.isFlying && remaining > 0
                    result.success(
                        mapOf(
                            "active" to active,
                            "remainingMillis" to remaining,
                            "route" to FlightMonitorService.currentRoute,
                            "weather" to FlightMonitorService.currentWeather
                        )
                    )
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getInstalledApps(): ArrayList<Any> {
        val pm = packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = pm.queryIntentActivities(mainIntent, 0)
        val apps = ArrayList<Any>()
        val seen = HashSet<String>()

        for (info in resolveInfos) {
            val pkg = info.activityInfo.packageName
            if (pkg == packageName || seen.contains(pkg)) continue
            seen.add(pkg)
            val label = info.loadLabel(pm).toString()
            val entry = HashMap<String, String>()
            entry["name"] = label
            entry["package"] = pkg
            apps.add(entry)
        }

        apps.sortBy { item ->
            val map = item as? Map<*, *>
            (map?.get("name") as? String)?.lowercase() ?: ""
        }
        return apps
    }

    private fun hasUsageStatsPermission(): Boolean {
        val appOps = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                packageName
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                packageName
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun hasOverlayPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
    }
}
