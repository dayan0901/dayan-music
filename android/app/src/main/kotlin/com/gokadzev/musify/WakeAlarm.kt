package com.gokadzev.musify

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import java.io.File
import java.util.Calendar

/**
 * The alarm that wakes the user with a song. Android keeps the time and a file
 * of the song lies on the phone, so it needs neither the open app nor internet.
 */
object WakeAlarm {
    private const val SNOOZE_MINUTES = 10

    private fun store(context: Context): SharedPreferences =
        context.getSharedPreferences("wake_alarm", Context.MODE_PRIVATE)

    data class Settings(
        val isOn: Boolean,
        val hour: Int,
        val minute: Int,
        /** Monday is bit 0. Zero rings once. */
        val days: Int,
        val title: String,
        val artist: String,
        val path: String,
        val stopLabel: String,
        val snoozeLabel: String,
        val channelLabel: String,
    )

    fun read(context: Context) = store(context).run {
        Settings(
            isOn = getBoolean("isOn", false),
            hour = getInt("hour", 7),
            minute = getInt("minute", 0),
            days = getInt("days", 0),
            title = getString("title", "").orEmpty(),
            artist = getString("artist", "").orEmpty(),
            path = getString("path", "").orEmpty(),
            stopLabel = getString("stopLabel", null) ?: "Stop",
            snoozeLabel = getString("snoozeLabel", null) ?: "10 more minutes",
            channelLabel = getString("channelLabel", null) ?: "Wake up with music",
        )
    }

    fun save(context: Context, settings: Settings) {
        store(context).edit()
            .putBoolean("isOn", settings.isOn)
            .putInt("hour", settings.hour)
            .putInt("minute", settings.minute)
            .putInt("days", settings.days)
            .putString("title", settings.title)
            .putString("artist", settings.artist)
            .putString("path", settings.path)
            .putString("stopLabel", settings.stopLabel)
            .putString("snoozeLabel", settings.snoozeLabel)
            .putString("channelLabel", settings.channelLabel)
            .remove("snoozedUntil")
            .commit()
        schedule(context)
    }

    /** When it rings next, or null. */
    fun nextTime(context: Context, now: Long = System.currentTimeMillis()): Long? {
        val snoozed = store(context).getLong("snoozedUntil", 0)
        val settings = read(context)
        val regular = if (settings.isOn) nextTime(settings, now) else null
        return listOfNotNull(snoozed.takeIf { it > now }, regular).minOrNull()
    }

    fun nextTime(settings: Settings, now: Long): Long {
        val time = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, settings.hour)
            set(Calendar.MINUTE, settings.minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        for (step in 0..7) {
            // Calendar counts from Sunday as 1.
            val day = (time.get(Calendar.DAY_OF_WEEK) + 5) % 7
            val isWanted = settings.days == 0 || settings.days and (1 shl day) != 0
            if (isWanted && time.timeInMillis > now) break
            time.add(Calendar.DAY_OF_YEAR, 1)
        }
        return time.timeInMillis
    }

    private fun ringIntent(context: Context) = PendingIntent.getBroadcast(
        context,
        1,
        Intent(context, AlarmReceiver::class.java).setAction(AlarmReceiver.RING),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun schedule(context: Context) {
        val manager = context.getSystemService(AlarmManager::class.java)
        val ring = ringIntent(context)
        manager.cancel(ring)
        val time = nextTime(context) ?: return
        val open = PendingIntent.getActivity(
            context,
            2,
            Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val isExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || manager.canScheduleExactAlarms()
        if (isExact) {
            // The only kind that Android never moves, and it shows in the status bar.
            manager.setAlarmClock(AlarmManager.AlarmClockInfo(time, open), ring)
        } else {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, ring)
        }
    }

    /** It rang: an alarm for one morning is over, others get their next day. */
    fun onRang(context: Context) {
        val store = store(context)
        val wasSnoozed = store.getLong("snoozedUntil", 0) > 0
        store.edit().remove("snoozedUntil").apply {
            if (!wasSnoozed && read(context).days == 0) putBoolean("isOn", false)
        }.commit()
        schedule(context)
    }

    fun snooze(context: Context) {
        store(context).edit()
            .putLong("snoozedUntil", System.currentTimeMillis() + SNOOZE_MINUTES * 60_000L)
            .commit()
        schedule(context)
    }

    fun songFile(context: Context): File? =
        read(context).path.takeIf { it.isNotEmpty() }?.let(::File)?.takeIf { it.length() > 0 }
}
