package com.example.eunora.usage

import android.app.AppOpsManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import com.example.eunora.MainActivity

/** Started only from a visible, confirmed focus; no boot or sticky restart. */
class UsageCaptureService : Service() {
    private lateinit var runtime: UsageCaptureRuntime
    private var token = -1L
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF -> runtime.screen(SignalKind.SCREEN_OFF)
                Intent.ACTION_SCREEN_ON -> runtime.screen(SignalKind.SCREEN_ON)
                Intent.ACTION_USER_PRESENT -> runtime.screen(SignalKind.UNLOCK)
            }
        }
    }
    private val accessListener = AppOpsManager.OnOpChangedListener { _, _ -> runtime.permissionChanged() }
    private val poll = object : Runnable {
        override fun run() {
            try { runtime.collect() } catch (_: Exception) { runCatching { runtime.stop("unavailable", System.currentTimeMillis()) } }
            if (runtime.serviceRunning) runtime.worker.postDelayed(this, USAGE_POLL_MS)
        }
    }

    override fun onCreate() {
        super.onCreate()
        runtime = UsageCaptureRuntime.get(this)
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("eunora_usage", "Captura durante el foco", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val stop = PendingIntent.getService(this, 1, Intent(this, UsageCaptureService::class.java).setAction("stop"), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "eunora_usage") else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder.setSmallIcon(android.R.drawable.ic_menu_recent_history)
            .setContentTitle("Foco de Eunora")
            .setContentText("Captura local sujeta a permiso y consentimiento. Puedes pausarla.")
            .setContentIntent(open).setOngoing(true)
            .addAction(Notification.Action.Builder(null, "Pausar captura", stop).build()).build()
        if (Build.VERSION.SDK_INT >= 34) startForeground(84, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        else startForeground(84, notification)
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF); addAction(Intent.ACTION_SCREEN_ON); addAction(Intent.ACTION_USER_PRESENT)
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        else {
            @Suppress("DEPRECATION")
            registerReceiver(receiver, filter)
        }
        getSystemService(AppOpsManager::class.java).startWatchingMode(AppOpsManager.OPSTR_GET_USAGE_STATS, packageName, accessListener)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") { runtime.userStopped(); stopSelf(); return START_NOT_STICKY }
        token = intent?.getLongExtra("generation", -1) ?: -1
        runtime.serviceStarted(token)
        runtime.worker.removeCallbacks(poll)
        runtime.worker.postDelayed(poll, USAGE_POLL_MS)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        runtime.worker.removeCallbacks(poll)
        getSystemService(AppOpsManager::class.java).stopWatchingMode(accessListener)
        unregisterReceiver(receiver)
        runtime.serviceStopped(token)
        super.onDestroy()
    }
    override fun onBind(intent: Intent?): IBinder? = null
}
