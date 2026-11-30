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
                    val apps = call.argument<List<String>>("blockedApps") ?: emptyList()
                    val durationMillis = (call.argument<Number>("durationMillis") ?: 900000).toLong()
                    val route = call.argument<String>("route") ?: "En vuelo"
                    val weather = call.argument<String>("weather") ?: "despejado"

                    val serviceIntent = Intent(this, FlightMonitorService::class.java).apply {
                        putStringArrayListExtra("blockedApps", ArrayList(apps))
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

    private fun getInstalledApps(): List> {
        val pm = packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = pm.queryIntentActivities(mainIntent, 0)
        val apps = mutableListOf>()
        val seen = mutableSetOf<String>()

        for (info in resolveInfos) {
            val pkg = info.activityInfo.packageName
            if (pkg == packageName || seen.contains(pkg)) continue
            seen.add(pkg)
            val label = info.loadLabel(pm).toString()
            apps.add(mapOf("name" to label, "package" to pkg))
        }
        return apps.sortedBy { it["name"]?.lowercase() }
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
