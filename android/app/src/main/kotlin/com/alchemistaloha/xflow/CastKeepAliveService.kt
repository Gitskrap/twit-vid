package com.alchemistaloha.xflow

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import com.google.android.gms.cast.framework.CastContext

/**
 * Keep the sender process and its LAN video relay available during a
 * user-initiated Cast session. Never restart after a kill, or start at boot.
 * Task removal means explicit closure, not Home or screen lock.
 */
class CastKeepAliveService : Service() {
    companion object {
        private const val CHANNEL_ID = "twit_vid_cast_playback"
        private const val NOTIFICATION_ID = 3801
        private const val ACTION_STOP = "fr.twittervideo.client.STOP_CAST"
        var requested = false
        var ownsCast = false
        var running = false
            private set
        var listener: ((String) -> Unit)? = null

        fun endOwnedSession(context: Context) {
            if (!ownsCast) return
            ownsCast = false
            requested = false
            try {
                CastContext.getSharedInstance(context).sessionManager.endCurrentSession(true)
            } catch (_: Exception) {
                // A disconnected receiver or a force-stopped process may
                // prevent delivery; the local proxy will still be closed.
            }
            try { listener?.invoke("nativeStop") } catch (_: Exception) {}
            context.stopService(Intent(context, CastKeepAliveService::class.java))
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            endOwnedSession(this)
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            // A stop may arrive while Android is launching this service.
            // Promote first, then immediately release if no longer requested.
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            if (!requested) {
                stopSelf()
                return START_NOT_STICKY
            }
            if (wakeLock?.isHeld != true) {
                val manager = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = manager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "TwitVid:CastRelay").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
            running = true
            try { listener?.invoke("serviceStarted") } catch (_: Exception) {}
        } catch (_: Exception) {
            requested = false
            try { listener?.invoke("serviceFailed") } catch (_: Exception) {}
            stopSelf()
        }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL_ID, "Lecture Chromecast", NotificationManager.IMPORTANCE_LOW
            ).apply { setSound(null, null); enableVibration(false) })
        }
        val open = PendingIntent.getActivity(this, 3801,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 3802,
            Intent(this, CastKeepAliveService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        return builder.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("Twitter vidéo")
            .setContentText("Diffusion Chromecast en cours")
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(android.R.drawable.ic_media_pause, "Arrêter le Cast", stop)
            .build()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        endOwnedSession(this)
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    @Suppress("DEPRECATION")
    override fun onDestroy() {
        running = false
        requested = false
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        stopForeground(true)
        super.onDestroy()
    }
}
