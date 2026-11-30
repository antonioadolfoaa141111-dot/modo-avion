package com.modoavion.modo_avion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

class FlightMonitorService : Service() {

    companion object {
        const val CHANNEL_ID = "modo_avion_flight_channel"
        const val NOTIFICATION_ID = 101
        var isFlying: Boolean = false
        var endTimeMillis: Long = 0L
        var blockedApps: Set<String> = emptySet()
        var currentRoute: String = ""
        var currentWeather: String = "despejado"
    }

    private val handler = Handler(Looper.getMainLooper())
    private var lastDetectedPackage: String = ""

    private val checkRunnable = object : Runnable {
        override fun run() {
            if (!isFlying) {
                stopSelf()
                return
            }

            val now = System.currentTimeMillis()
            if (now >= endTimeMillis) {
                isFlying = false
                stopSelf()
                return
            }

            val currentApp = getForegroundPackage()
            if (currentApp.isNotEmpty()) {
                lastDetectedPackage = currentApp
            }

            if (blockedApps.contains(lastDetectedPackage) && lastDetectedPackage != packageName) {
                bringAppToFront()
            }

            handler.postDelayed(this, 800)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action == "STOP") {
            isFlying = false
            handler.removeCallbacks(checkRunnable)
            stopSelf()
            return START_NOT_STICKY
        }

        val apps = intent?.getStringArrayListExtra("blockedApps") ?: arrayListOf()
        val durationMillis = intent?.getLongExtra("durationMillis", 900_000L) ?: 900_000L
        currentRoute = intent?.getStringExtra("route") ?: "En vuelo"
        currentWeather = intent?.getStringExtra("weather") ?: "despejado"

        blockedApps = apps.toSet()
        endTimeMillis = System.currentTimeMillis() + durationMillis
        isFlying = true

        createNotificationChannel()
        val notification = buildNotification()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        handler.removeCallbacks(checkRunnable)
        handler.post(checkRunnable)

        return START_STICKY
    }

    private fun getForegroundPackage(): String {
        val usm = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val endTime = System.currentTimeMillis()
        val beginTime = endTime - 10_000
        val events = usm.queryEvents(beginTime, endTime)
        val event = UsageEvents.Event()
        var latestPackage = ""

        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val isResumed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                event.eventType == UsageEvents.Event.ACTIVITY_RESUMED
            } else {
                @Suppress("DEPRECATION")
                event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND
            }
            if (isResumed) {
                latestPackage = event.packageName
            }
        }
        return latestPackage
    }

    private fun bringAppToFront() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
        }
        startActivity(launchIntent)
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Vuelo activo",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Mantiene activo el bloqueo de aplicaciones durante tu vuelo."
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java)
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, openIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle("Modo Avión activo")
            .setContentText("Vuelo: $currentRoute")
            .setSmallIcon(android.R.drawable.ic_menu_compass)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        handler.removeCallbacks(checkRunnable)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
