package com.example.eunora.focus

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ResultReceiver
import com.example.eunora.MainActivity

/** A user-started timer notice. No usage access, credentials, or network calls. */
class FocusOngoingService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var owner: String? = null
    private var end = 0L
    private var paused = false
    private var phase = "work"
    private var pending = false
    private val expiry = Runnable { stopSelf() }
    private val testAlarm = Runnable {
        if (owner != null && !pending && !paused && phase == "work" && System.currentTimeMillis() < end) {
            getSystemService(NotificationManager::class.java).notify(87, builder("eunora_focus_test")
                .setContentTitle("Prueba de aviso de enfoque")
                .setContentText("Este aviso de prueba no registra una intervención ni uso de otras apps.")
                .setAutoCancel(true).build())
        }
    }
    companion object {
        private var active: FocusOngoingService? = null
        fun stop(context: Context) {
            context.stopService(Intent(context, FocusOngoingService::class.java))
        }
        fun forget(context: Context, owner: String?) {
            if (owner != null && active?.owner == owner) stop(context)
        }
        fun updateIfRunning(command: Intent): Boolean {
            val service = active ?: return false
            if (service.owner != command.getStringExtra("owner")) return false
            service.applyCommand(command)
            return true
        }
        fun markPending(owner: String): Boolean {
            val service = active ?: return false
            if (service.owner != owner) return false
            service.pending = true
            service.showNotice()
            return true
        }
        fun test(): Boolean {
            val service = active ?: return false
            if (service.pending || service.paused || service.phase != "work" || service.end <= System.currentTimeMillis() + 10_000) return false
            service.handler.removeCallbacks(service.testAlarm)
            service.handler.postDelayed(service.testAlarm, 10_000)
            return true
        }
    }
    override fun onCreate() {
        super.onCreate()
        active = this
        if (Build.VERSION.SDK_INT >= 26) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("eunora_focus_running", "Enfoque en curso", NotificationManager.IMPORTANCE_LOW))
            manager.createNotificationChannel(NotificationChannel("eunora_focus_test", "Pruebas de aviso de enfoque", NotificationManager.IMPORTANCE_HIGH))
        }
    }
    private fun builder(channel: String): Notification.Builder {
        val open = PendingIntent.getActivity(this, 86, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel) else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).apply {
                if (channel == "eunora_focus_test") { setPriority(Notification.PRIORITY_HIGH); setDefaults(Notification.DEFAULT_SOUND) }
            }
        }
        return builder.setSmallIcon(android.R.drawable.ic_menu_recent_history).setContentIntent(open)
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val command = intent ?: run { stopSelf(); return START_NOT_STICKY }
        applyCommand(command)
        @Suppress("DEPRECATION")
        command.getParcelableExtra<ResultReceiver>("ready")?.send(android.app.Activity.RESULT_OK, null)
        return START_NOT_STICKY
    }
    private fun applyCommand(command: Intent) {
        val nextOwner = command.getStringExtra("owner")
        if (nextOwner == null) { stopSelf(); return }
        if (owner != nextOwner) {
            handler.removeCallbacks(testAlarm)
            getSystemService(NotificationManager::class.java).cancel(87)
        }
        owner = nextOwner
        end = command.getLongExtra("end", 0)
        paused = command.getBooleanExtra("paused", false)
        phase = command.getStringExtra("phase") ?: "work"
        pending = command.getBooleanExtra("pending", false)
        showNotice()
    }
    private fun showNotice() {
        val rest = phase == "rest"
        val notification = builder("eunora_focus_running")
            .setContentTitle(if (pending) "Sincronizando enfoque" else if (paused) "${if (rest) "Descanso" else "Enfoque"} en pausa" else if (rest) "Descanso en curso" else "Enfoque en curso")
            .setContentText(if (pending) "Esperando confirmación del servidor." else if (paused) "Pausa solicitada. Abre Eunora para reanudar." else "El temporizador continúa al usar otras aplicaciones.")
            .setWhen(end).setUsesChronometer(!pending && !paused).setOngoing(true)
        if (Build.VERSION.SDK_INT >= 24) notification.setChronometerCountDown(true)
        if (Build.VERSION.SDK_INT >= 34) startForeground(86, notification.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        else startForeground(86, notification.build())
        handler.removeCallbacks(expiry)
        if (pending || paused) handler.removeCallbacks(testAlarm)
        else handler.postDelayed(expiry, (end - System.currentTimeMillis()).coerceAtLeast(0))
    }
    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        getSystemService(NotificationManager::class.java).cancel(87)
        if (active === this) active = null
        super.onDestroy()
    }
    override fun onBind(intent: Intent?): IBinder? = null
}
