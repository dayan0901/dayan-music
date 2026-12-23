package com.gokadzev.musify

import android.media.audiofx.DynamicsProcessing
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi

/**
 * Brings loud and quiet songs closer together with the phone's own audio
 * compressor. Needs Android 9; older phones ignore it.
 */
class VolumeLeveller {
    private var effect: DynamicsProcessing? = null
    private var sessionId = 0

    fun apply(sessionId: Int, enabled: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        if (enabled && effect != null && sessionId == this.sessionId) return

        effect?.release()
        effect = null
        if (!enabled || sessionId == 0) return
        try {
            effect = create(sessionId)
            this.sessionId = sessionId
        } catch (e: RuntimeException) {
            // Some phones ship without this effect. Music plays on unchanged.
            Log.w("VolumeLeveller", "Not supported on this phone", e)
        }
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun create(sessionId: Int): DynamicsProcessing {
        val config = DynamicsProcessing.Config.Builder(
            DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
            CHANNELS,
            false, 0, // no equaliser before the compressor
            true, 1, // one compressor band for the whole sound
            false, 0, // no equaliser after it
            true, // limiter, so that the boost never distorts
        ).build()

        return DynamicsProcessing(0, sessionId, config).apply {
            setMbcBandAllChannelsTo(
                0,
                DynamicsProcessing.MbcBand(
                    true, // enabled
                    20_000f, // upper edge of the band in Hz
                    80f, // attack in ms, slow enough to keep drums lively
                    800f, // release in ms, slow enough not to pump
                    2.5f, // ratio
                    -26f, // threshold in dB
                    10f, // knee in dB
                    -90f, // noise gate in dB, effectively off
                    1f, // expander ratio, off
                    0f, // gain before in dB
                    6f, // gain after in dB, brings quiet songs up
                ),
            )
            setLimiterAllChannelsTo(
                DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -1f, 0f),
            )
            setEnabled(true)
        }
    }

    private companion object {
        const val CHANNELS = 2
    }
}
