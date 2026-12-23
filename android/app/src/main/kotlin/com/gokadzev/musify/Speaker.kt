package com.gokadzev.musify

import android.content.Context
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import java.util.Locale

/** Speaks short sentences with the voice installed on the phone. */
class Speaker(context: Context) {
    private class Request(
        val text: String,
        val language: String,
        val onDone: (Boolean) -> Unit,
    )

    private val mainThread = Handler(Looper.getMainLooper())
    private var isReady: Boolean? = null
    private var current: Request? = null
    private var currentId = 0

    private val engine: TextToSpeech = TextToSpeech(context) { status ->
        mainThread.post { onReady(status == TextToSpeech.SUCCESS) }
    }

    /** Replaces whatever is being spoken. [onDone] is called exactly once. */
    fun speak(text: String, language: String, onDone: (Boolean) -> Unit) {
        finish(false)
        current = Request(text, language, onDone)
        currentId++
        // The engine takes a moment to load the first time.
        if (isReady != null) start()
    }

    private fun onReady(success: Boolean) {
        isReady = success
        if (success) {
            engine.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            engine.setOnUtteranceProgressListener(
                object : UtteranceProgressListener() {
                    override fun onStart(id: String?) = Unit
                    override fun onDone(id: String?) = report(id, true)
                    override fun onStop(id: String?, interrupted: Boolean) = report(id, false)

                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String?) = report(id, false)
                    override fun onError(id: String?, code: Int) = report(id, false)
                },
            )
        }
        if (current != null) start()
    }

    private fun start() {
        val request = current ?: return
        if (isReady != true) return finish(false)

        val wanted = Locale.forLanguageTag(request.language)
        if (engine.setLanguage(wanted) < TextToSpeech.LANG_AVAILABLE) {
            // Without this voice the phone's default one still says the name.
            engine.setLanguage(Locale.getDefault())
        }
        findBestVoice(wanted)?.let { engine.voice = it }
        engine.setSpeechRate(0.96f)
        val status = engine.speak(
            request.text,
            TextToSpeech.QUEUE_FLUSH,
            null,
            currentId.toString(),
        )
        if (status != TextToSpeech.SUCCESS) finish(false)
    }

    /**
     * Phones often start with a basic voice although better ones are there.
     * Voices that still need a download are left out.
     */
    private fun findBestVoice(locale: Locale): Voice? = try {
        engine.voices.orEmpty()
            .filter { it.locale.language == locale.language }
            .filter { TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty() }
            .maxWithOrNull(
                compareBy<Voice> { it.quality }
                    .thenBy { it.locale.country == locale.country }
                    .thenByDescending { it.latency },
            )
    } catch (e: RuntimeException) {
        // Some speech engines fail to list their voices.
        null
    }

    private fun report(id: String?, success: Boolean) {
        mainThread.post { if (id == currentId.toString()) finish(success) }
    }

    private fun finish(success: Boolean) {
        val request = current ?: return
        current = null
        request.onDone(success)
    }
}
