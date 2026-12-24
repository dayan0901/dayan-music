package com.gokadzev.musify

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.speech.RecognizerIntent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Connects the Dart side to [NativeBridge] and shows the speech dialog. */
class MainActivity : AudioServiceActivity() {
    private var pendingResult: MethodChannel.Result? = null
    private var microphoneAnswer: ((Boolean) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeBridge.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger, this)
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

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode != MICROPHONE_REQUEST) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
            return
        }
        microphoneAnswer?.invoke(
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED,
        )
        microphoneAnswer = null
    }

    private companion object {
        const val MICROPHONE_REQUEST = 7302
        const val VOICE_REQUEST = 7301
    }
}
