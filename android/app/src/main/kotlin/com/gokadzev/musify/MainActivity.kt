package com.gokadzev.musify

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.speech.RecognizerIntent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Connects the Dart side to [NativeBridge] and shows the speech dialog. */
class MainActivity : AudioServiceActivity() {
    private var pendingResult: MethodChannel.Result? = null
    private var microphoneAnswer: ((Boolean) -> Unit)? = null
    private var notificationAnswer: ((Boolean) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeBridge.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger, this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        useFastestScreen()
    }

    /**
     * Many phones show 90 or 120 pictures a second but give an app only 60
     * until it asks. The phone still decides, for example to save battery.
     */
    private fun useFastestScreen() {
        // A television would go black for a moment while it changes.
        val screen = resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK
        if (screen == Configuration.UI_MODE_TYPE_TELEVISION) return
        @Suppress("DEPRECATION")
        val display = windowManager.defaultDisplay ?: return
        val now = display.mode
        val fastest = display.supportedModes
            .filter {
                it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight
            }
            .maxByOrNull { it.refreshRate } ?: return
        if (fastest.refreshRate <= now.refreshRate) return
        window.attributes = window.attributes.apply { preferredDisplayModeId = fastest.modeId }
    }

    override fun onStart() {
        super.onStart()
        FriendMail.isAppVisible = true
        FriendMail.clear(this)
    }

    override fun onStop() {
        FriendMail.isAppVisible = false
        super.onStop()
    }

    override fun onDestroy() {
        NativeBridge.detachActivity(this)
        pendingResult?.success(null)
        pendingResult = null
        super.onDestroy()
    }

    fun listen(call: MethodCall, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("busy", "Voice input is already open", null)
            return
        }

        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH,
            )
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            call.argument<String>("language")?.let {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, it)
            }
            call.argument<String>("prompt")?.let {
                putExtra(RecognizerIntent.EXTRA_PROMPT, it)
            }
        }

        pendingResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, VOICE_REQUEST)
        } catch (e: ActivityNotFoundException) {
            pendingResult = null
            result.error("unavailable", "No speech recogniser installed", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != VOICE_REQUEST) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val text = data
            ?.takeIf { resultCode == Activity.RESULT_OK }
            ?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            ?.firstOrNull()
        pendingResult?.success(text)
        pendingResult = null
    }

    fun askForMicrophone(answer: (Boolean) -> Unit) {
        val permission = Manifest.permission.RECORD_AUDIO
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            answer(true)
            return
        }
        microphoneAnswer?.invoke(false)
        microphoneAnswer = answer
        requestPermissions(arrayOf(permission), MICROPHONE_REQUEST)
    }

    /** Before Android 13 nobody has to be asked. */
    fun askForNotifications(answer: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            answer(getSystemService(NotificationManager::class.java).areNotificationsEnabled())
            return
        }
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            answer(true)
            return
        }
        notificationAnswer?.invoke(false)
        notificationAnswer = answer
        requestPermissions(arrayOf(permission), NOTIFICATION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        val isAllowed = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        if (requestCode == NOTIFICATION_REQUEST) {
            notificationAnswer?.invoke(isAllowed)
            notificationAnswer = null
            return
        }
        if (requestCode != MICROPHONE_REQUEST) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
            return
        }
        microphoneAnswer?.invoke(isAllowed)
        microphoneAnswer = null
    }

    private companion object {
        const val MICROPHONE_REQUEST = 7302
        const val NOTIFICATION_REQUEST = 7303
        const val VOICE_REQUEST = 7301
    }
}
