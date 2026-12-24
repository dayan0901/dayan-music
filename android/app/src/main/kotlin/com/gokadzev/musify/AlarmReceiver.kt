package com.gokadzev.musify

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Rings, and sets the alarm again after a restart, an update or a new time zone. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == RING) {
            AlarmService.start(context)
        } else {
            WakeAlarm.schedule(context)
            FriendMail.schedule(context)
        }
    }

    companion object {
        const val RING = "app.dayan.alarm.RING"
    }
}
