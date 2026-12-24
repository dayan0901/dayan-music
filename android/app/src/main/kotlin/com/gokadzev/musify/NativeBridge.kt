package com.gokadzev.musify

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.ConnectivityManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Phone features used from Dart. It belongs to the process rather than to the
 * activity, because music and the widget keep working while the app is closed.
 */
object NativeBridge {
    private var channel: MethodChannel? = null
    private var activity: MainActivity? = null
    private var speaker: Speaker? = null
    private val leveller = VolumeLeveller()
    private var recorder: VoiceRecorder? = null
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Whether the player is running and can react to widget buttons. */
    val isRunning: Boolean get() = channel != null

    fun attach(context: Context, messenger: BinaryMessenger, activity: MainActivity) {
        this.activity = activity
        channel = MethodChannel(messenger, "dayan/native").apply {
            setMethodCallHandler { call, result -> handle(context, call, result) }
        }
    }

    fun detachActivity(activity: MainActivity) {
        if (this.activity === activity) this.activity = null
    }

    fun sendWidgetAction(action: String) {
        channel?.invokeMethod("widgetAction", action)
    }

    private fun isTelevision(context: Context): Boolean {
        val mode = context.getSystemService(UiModeManager::class.java)
        val packages = context.packageManager
        return mode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packages.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packages.hasSystemFeature("amazon.hardware.fire_tv")
    }

    private fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "listen" ->
                activity?.listen(call, result)
                    ?: result.error("unavailable", "The app is not open", null)
            "speak" -> {
                val speaker = speaker ?: Speaker(context).also { speaker = it }
                speaker.speak(
                    call.argument<String>("text").orEmpty(),
                    call.argument<String>("language") ?: "en-IN",
                ) { result.success(it) }
            }
            "setVolumeLevelling" -> {
                leveller.apply(
                    call.argument<Int>("sessionId") ?: 0,
                    call.argument<Boolean>("enabled") ?: false,
                )
                result.success(null)
            }
            "isTelevision" -> result.success(isTelevision(context))
            "installedAt" -> result.success(
                context.packageManager.getPackageInfo(context.packageName, 0).firstInstallTime,
            )
            "installApp" -> result.success(
                UpdateFiles.install(context, call.argument<String>("path").orEmpty()),
            )
            "saveFriendMail" -> {
                val mail = call.argument<String>("mail")
                worker.execute {
                    // Never worth a crash: the app itself has every message.
                    val isSaved = runCatching { FriendMail.save(context, mail) }.isSuccess
                    main.post { result.success(isSaved) }
                }
            }
            "checkFriendMail" -> {
                worker.execute { runCatching { FriendMail.check(context) } }
                result.success(null)
            }
            "askForNotifications" ->
                activity?.askForNotifications { result.success(it) } ?: result.success(false)
            "readAlarm" -> {
                val alarm = WakeAlarm.read(context)
                val next = WakeAlarm.nextTime(context)
                result.success(
                    mapOf(
                        // While it waits for ten more minutes it can be switched off.
                        "isOn" to (next != null),
                        "hour" to alarm.hour,
                        "minute" to alarm.minute,
                        "days" to alarm.days,
                        "title" to alarm.title,
                        "artist" to alarm.artist,
                        "path" to alarm.path,
                        "next" to next,
                    ),
                )
            }
            "saveAlarm" -> {
                val alarm = WakeAlarm.read(context)
                fun text(name: String, old: String) = call.argument<String>(name) ?: old
                WakeAlarm.save(
                    context,
                    alarm.copy(
                        isOn = call.argument<Boolean>("isOn") ?: alarm.isOn,
                        hour = call.argument<Int>("hour") ?: alarm.hour,
                        minute = call.argument<Int>("minute") ?: alarm.minute,
                        days = call.argument<Int>("days") ?: alarm.days,
                        title = text("title", alarm.title),
                        artist = text("artist", alarm.artist),
                        path = text("path", alarm.path),
                        stopLabel = text("stopLabel", alarm.stopLabel),
                        snoozeLabel = text("snoozeLabel", alarm.snoozeLabel),
                        channelLabel = text("channelLabel", alarm.channelLabel),
                    ),
                )
                result.success(WakeAlarm.nextTime(context))
            }
            "testAlarm" -> {
                AlarmService.start(context, isTest = true)
                result.success(null)
            }
            "stopAlarm" -> {
                AlarmService.send(context, AlarmService.STOP)
                result.success(null)
            }
            "isUnmetered" -> {
                val manager = context.getSystemService(ConnectivityManager::class.java)
                result.success(manager.activeNetwork != null && !manager.isActiveNetworkMetered)
            }
            "downlinkKbps" -> {
                val manager = context.getSystemService(ConnectivityManager::class.java)
                result.success(
                    manager.getNetworkCapabilities(manager.activeNetwork)?.linkDownstreamBandwidthKbps,
                )
            }
            "updateWidget" -> {
                PlayerWidget.save(
                    context,
                    title = call.argument<String>("title").orEmpty(),
                    artist = call.argument<String>("artist").orEmpty(),
                    isPlaying = call.argument<Boolean>("isPlaying") ?: false,
                    coverPath = call.argument<String>("coverPath"),
                )
                result.success(null)
            }
            "startRecording" -> {
                val activity = activity
                if (activity == null) {
                    result.error("unavailable", "The app is not open", null)
                } else {
                    activity.askForMicrophone { isAllowed ->
                        if (!isAllowed) {
                            result.success(false)
                        } else {
                            try {
                                val recorder =
                                    recorder ?: VoiceRecorder(context).also { recorder = it }
                                recorder.start()
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("failed", e.message, null)
                            }
                        }
                    }
                }
            }
            "stopRecording" -> result.success(recorder?.stop())
            "cancelRecording" -> {
                recorder?.cancel()
                result.success(null)
            }
            "shrinkPhoto" -> {
                val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                val maxSide = call.argument<Int>("maxSide") ?: 1600
                worker.execute {
                    val photo = try {
                        PhotoShrinker.shrink(bytes, maxSide)
                    } catch (e: Throwable) {
                        // Also when a huge picture does not fit in memory.
                        null
                    }
                    main.post { result.success(photo) }
                }
            }
            else -> result.notImplemented()
        }
    }
}
