package com.gokadzev.musify

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import kotlin.math.pow

/** Plays the song of the alarm, softly at first and then louder. */
class AlarmService : Service() {
    private var player: MediaPlayer? = null
    private val main = Handler(Looper.getMainLooper())
    private var startedAt = 0L
    private var isTest = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            STOP -> finish()
            SNOOZE -> {
                WakeAlarm.snooze(this)
                finish()
            }
            else -> {
                isTest = intent?.getBooleanExtra(TEST, false) ?: false
                show()
                if (!isTest) WakeAlarm.onRang(this)
                ring()
            }
        }
        return START_NOT_STICKY
    }

    private fun action(name: String, code: Int) = PendingIntent.getService(
        this,
        code,
        Intent(this, AlarmService::class.java).setAction(name),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun show() {
        val settings = WakeAlarm.read(this)
        val screen = PendingIntent.getActivity(
            this,
            3,
            Intent(this, AlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL,
                settings.channelLabel,
                NotificationManager.IMPORTANCE_HIGH,
            )
            // The song is the sound.
            channel.setSound(null, null)
            channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_MAX)
        }
        @Suppress("DEPRECATION")
        val notification = builder
            .setSmallIcon(R.drawable.ic_notification_dayan)
            .setContentTitle(settings.title.ifEmpty { settings.channelLabel })
            .setContentText(settings.artist)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setContentIntent(screen)
            .setFullScreenIntent(screen, true)
            .addAction(0, settings.snoozeLabel, action(SNOOZE, 5))
            .addAction(0, settings.stopLabel, action(STOP, 4))
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTICE, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTICE, notification)
        }
    }

    private fun ring() {
        release()
        isRinging = true
        makeAudible()
        // Whatever plays now makes room.
        @Suppress("DEPRECATION")
        getSystemService(AudioManager::class.java).requestAudioFocus(
            focusListener,
            AudioManager.STREAM_ALARM,
            AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
        )
        val song = WakeAlarm.songFile(this)?.let(Uri::fromFile)
        // Whatever happens to the song, something has to ring.
        play(song) || play(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)) ||
            play(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
        startedAt = System.currentTimeMillis()
        main.removeCallbacksAndMessages(null)
        main.post(louder)
        main.postDelayed(::finish, if (isTest) TEST_LENGTH else LONGEST)
    }

    /** An alarm that is turned down completely would wake nobody. */
    private fun makeAudible() {
        val audio = getSystemService(AudioManager::class.java)
        try {
            if (audio.getStreamVolume(AudioManager.STREAM_ALARM) <= 1) {
                val most = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                audio.setStreamVolume(AudioManager.STREAM_ALARM, (most * 2 + 4) / 5, 0)
            }
        } catch (e: SecurityException) {
            // "Do not disturb" does not let the app change it.
        }
    }

    private fun play(sound: Uri?): Boolean {
        if (sound == null) return false
        val next = MediaPlayer()
        return try {
            next.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            next.setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            next.setDataSource(applicationContext, sound)
            next.isLooping = true
            next.setVolume(0.02f, 0.02f)
            next.setOnErrorListener { broken, _, _ ->
                // A file that breaks in the middle must not end the alarm.
                if (player === broken) {
                    release()
                    play(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM))
                }
                true
            }
            next.prepare()
            next.start()
            player = next
            true
        } catch (e: Exception) {
            next.release()
            false
        }
    }

    private val louder = object : Runnable {
        override fun run() {
            val length = if (isTest) TEST_LENGTH * 0.8 else LOUD_AFTER.toDouble()
            val part = ((System.currentTimeMillis() - startedAt) / length).coerceIn(0.0, 1.0)
            val volume = (0.02 + 0.98 * part.pow(1.8)).toFloat()
            try {
                player?.setVolume(volume, volume)
            } catch (e: IllegalStateException) {
                return
            }
            if (part < 1) main.postDelayed(this, 200)
        }
    }

    private fun release() {
        player?.let {
            try {
                it.stop()
            } catch (e: IllegalStateException) {
                // It never began.
            }
            it.release()
        }
        player = null
    }

    /** An alarm goes on, whoever else wants to be heard. */
    private val focusListener = AudioManager.OnAudioFocusChangeListener { }

    private fun finish() {
        isRinging = false
        @Suppress("DEPRECATION")
        getSystemService(AudioManager::class.java).abandonAudioFocus(focusListener)
        main.removeCallbacksAndMessages(null)
        release()
        AlarmActivity.close()
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopSelf()
    }

    override fun onDestroy() {
        isRinging = false
        main.removeCallbacksAndMessages(null)
        release()
        super.onDestroy()
    }

    companion object {
        const val STOP = "app.dayan.alarm.STOP"
        const val SNOOZE = "app.dayan.alarm.SNOOZE"
        private const val TEST = "isTest"
        private const val CHANNEL = "wake_alarm"
        private const val NOTICE = 7401
        private const val LOUD_AFTER = 60_000L
        private const val LONGEST = 15 * 60_000L
        private const val TEST_LENGTH = 15_000L

        var isRinging = false
            private set

        fun start(context: Context, isTest: Boolean = false) {
            val intent = Intent(context, AlarmService::class.java).putExtra(TEST, isTest)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun send(context: Context, action: String) {
            if (isRinging) context.startService(Intent(context, AlarmService::class.java).setAction(action))
        }
    }
}
