package com.odu.phone.sip

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Binder
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.odu.phone.data.OduStorage
import com.odu.phone.data.VoipStatusInfo
import com.odu.phone.net.OduApiClient
import com.odu.phone.ui.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

class SipForegroundService : Service() {
    companion object {
        const val ACTION_ANSWER = "com.odu.phone.ACTION_ANSWER"
        const val ACTION_HANGUP = "com.odu.phone.ACTION_HANGUP"
        const val ACTION_RELOAD_CONFIG = "com.odu.phone.ACTION_RELOAD_CONFIG"

        private const val CH_SIP = "odu_sip_service"
        private const val CH_CALL = "odu_incoming_call"
        private const val CH_SMS = "odu_sms_alerts"
        private const val NOTIF_FG = 1001
        private const val NOTIF_CALL = 1002
        private const val NOTIF_SMS = 1003
    }

    inner class LocalBinder : Binder() {
        fun getService(): SipForegroundService = this@SipForegroundService
    }

    private val binder = LocalBinder()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private lateinit var storage: OduStorage
    private val api = OduApiClient()
    lateinit var engine: OduSipEngine
        private set
    private var smsPollJob: Job? = null

    private val _smsEvents = MutableSharedFlow<Int>(extraBufferCapacity = 8)
    val smsEvents: SharedFlow<Int> = _smsEvents

    private val _voipStatus = MutableStateFlow<VoipStatusInfo?>(null)
    val voipStatus: StateFlow<VoipStatusInfo?> = _voipStatus

    override fun onCreate() {
        super.onCreate()
        storage = OduStorage(this)
        createChannels()
        engine = OduSipEngine(
            context = this,
            storage = storage,
            onIncomingCallNotify = { caller -> showIncomingCallNotification(caller) },
            onCallEndedNotify = { cancelNotification(NOTIF_CALL) }
        )
        startForeground(NOTIF_FG, buildServiceNotification("ODU Phone active"))
        engine.start(storage.loadConfig())
        startBackgroundSync()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_ANSWER -> engine.answer()
            ACTION_HANGUP -> engine.hangupOrReject()
            ACTION_RELOAD_CONFIG -> {
                engine.start(storage.loadConfig())
                refreshVoipStatusOnce()
            }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder = binder

    fun reloadConfig() {
        engine.start(storage.loadConfig())
        refreshVoipStatusOnce()
    }

    fun refreshVoipStatusOnce() {
        scope.launch {
            val cfg = storage.loadConfig()
            if (cfg.apiToken.isNotBlank()) {
                runCatching { api.getVoipStatus(cfg) }.onSuccess { _voipStatus.value = it }
            }
        }
    }

    private fun startBackgroundSync() {
        smsPollJob?.cancel()
        smsPollJob = scope.launch {
            var tick = 0
            while (isActive) {
                val cfg = storage.loadConfig()
                if (cfg.apiToken.isNotBlank()) {
                    if (tick % 4 == 0) {
                        runCatching { api.getVoipStatus(cfg) }.onSuccess { _voipStatus.value = it }
                    }
                    runCatching {
                        val msgs = api.getMessages(cfg, direction = "in")
                        val newest = msgs.maxByOrNull { it.id }
                        if (newest != null) {
                            val prev = storage.getLastNotifiedSmsId()
                            if (prev > 0 && newest.id > prev && !newest.isRead) {
                                showSmsNotification(newest.peer, newest.body)
                            }
                            if (newest.id > prev) {
                                storage.setLastNotifiedSmsId(newest.id)
                                _smsEvents.tryEmit(newest.id)
                            }
                        }
                    }
                }
                tick++
                delay(8000L)
            }
        }
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(
                NotificationChannel(CH_SIP, "ODU SIP Service", NotificationManager.IMPORTANCE_LOW)
            )
            nm.createNotificationChannel(
                NotificationChannel(CH_CALL, "Incoming Calls", NotificationManager.IMPORTANCE_HIGH)
            )
            nm.createNotificationChannel(
                NotificationChannel(CH_SMS, "Incoming SMS", NotificationManager.IMPORTANCE_HIGH)
            )
        }
    }

    private fun buildServiceNotification(text: String): Notification {
        val pi = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CH_SIP)
            .setSmallIcon(android.R.drawable.sym_action_call)
            .setContentTitle("ODU Phone")
            .setContentText(text)
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
    }

    private fun showIncomingCallNotification(caller: String) {
        val openPi = PendingIntent.getActivity(
            this, 1, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val ansPi = PendingIntent.getService(
            this, 2, Intent(this, SipForegroundService::class.java).setAction(ACTION_ANSWER),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val decPi = PendingIntent.getService(
            this, 3, Intent(this, SipForegroundService::class.java).setAction(ACTION_HANGUP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notif = NotificationCompat.Builder(this, CH_CALL)
            .setSmallIcon(android.R.drawable.sym_call_incoming)
            .setContentTitle("Incoming ODU VoIP Call")
            .setContentText(caller)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setContentIntent(openPi)
            .addAction(android.R.drawable.ic_menu_call, "Answer", ansPi)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Reject", decPi)
            .setAutoCancel(true)
            .build()
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTIF_CALL, notif)
    }

    private fun showSmsNotification(sender: String, body: String) {
        val pi = PendingIntent.getActivity(
            this, 4,
            Intent(this, MainActivity::class.java).putExtra("open_tab", "sms"),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notif = NotificationCompat.Builder(this, CH_SMS)
            .setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle("SMS from $sender")
            .setContentText(body.take(120))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTIF_SMS, notif)
    }

    private fun cancelNotification(id: Int) {
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(id)
    }

    override fun onDestroy() {
        smsPollJob?.cancel()
        engine.stop()
        scope.cancel()
        super.onDestroy()
    }
}
