package com.gokadzev.musify

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextClock
import android.widget.TextView

/** Shown over the lock screen while the alarm plays. */
class AlarmActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!AlarmService.isRinging) {
            finish()
            return
        }
        current = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(build())
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private fun text(content: String, size: Float, color: Int, isBold: Boolean = false) =
        TextView(this).apply {
            text = content
            textSize = size
            setTextColor(color)
            gravity = Gravity.CENTER
            maxLines = 2
            if (isBold) typeface = Typeface.DEFAULT_BOLD
        }

    private fun button(label: String, isMain: Boolean, onTap: () -> Unit) = Button(this).apply {
        text = label
        textSize = 18f
        isAllCaps = false
        stateListAnimator = null
        setTextColor(if (isMain) Color.BLACK else Color.WHITE)
        background = GradientDrawable().apply {
            cornerRadius = dp(32).toFloat()
            setColor(if (isMain) GREEN else 0x33FFFFFF)
        }
        setOnClickListener { onTap() }
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            dp(64),
        ).apply { topMargin = dp(14) }
    }

    private fun build(): View {
        val settings = WakeAlarm.read(this)
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(28), dp(96), dp(28), dp(56))
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(0xFF14532D.toInt(), 0xFF07130B.toInt(), Color.BLACK),
            )
            addView(TextClock(context).apply {
                textSize = 76f
                setTextColor(Color.WHITE)
                typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
                gravity = Gravity.CENTER
            })
            addView(text(settings.title, 22f, Color.WHITE, isBold = true).apply {
                setPadding(0, dp(28), 0, 0)
            })
            addView(text(settings.artist, 16f, 0xCCFFFFFF.toInt()).apply {
                setPadding(0, dp(6), 0, 0)
            })
            addView(View(context), LinearLayout.LayoutParams(1, 0, 1f))
            addView(button(settings.snoozeLabel, isMain = false) {
                AlarmService.send(context, AlarmService.SNOOZE)
                finish()
            })
            addView(button(settings.stopLabel, isMain = true) {
                AlarmService.send(context, AlarmService.STOP)
                finish()
            })
        }
    }

    override fun onDestroy() {
        if (current === this) current = null
        super.onDestroy()
    }

    companion object {
        private const val GREEN = 0xFF1ED760.toInt()
        private var current: AlarmActivity? = null

        fun close() {
            current?.finish()
        }
    }
}
