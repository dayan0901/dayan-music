package com.gokadzev.musify

import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import java.io.File

/** Records short voice messages, small enough for a slow connection. */
class VoiceRecorder(private val context: Context) {
    private var recorder: MediaRecorder? = null
    private var file: File? = null
    private var startedAt = 0L

    fun start() {
        cancel()
        val file = File(context.cacheDir, "voice.m4a")
        val recorder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(context)
            } else {
                @Suppress("DEPRECATION")
                MediaRecorder()
            }
        try {
            recorder.apply {
                setAudioSource(MediaRecorder.AudioSource.MIC)
                setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                setAudioChannels(1)
                setAudioSamplingRate(44100)
                setAudioEncodingBitRate(48000)
                setOutputFile(file.path)
                prepare()
                start()
            }
        } catch (e: Exception) {
            recorder.release()
            throw e
        }
        this.recorder = recorder
        this.file = file
        startedAt = SystemClock.elapsedRealtime()
    }

    /** Returns the path and length, or null when nothing usable was recorded. */
    fun stop(): Map<String, Any>? {
        val recorder = recorder ?: return null
        val length = SystemClock.elapsedRealtime() - startedAt
        this.recorder = null
        return try {
            recorder.stop()
            file?.let { mapOf("path" to it.path, "milliseconds" to length.toInt()) }
        } catch (e: RuntimeException) {
            // Stopped before anything was recorded.
            null
        } finally {
            recorder.release()
        }
    }

    fun cancel() {
        stop()
        file?.delete()
    }
}
