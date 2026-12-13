package com.bolkey.app.ui

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable

/**
 * Claude-inspired warm editorial design system for BolKey (Android):
 * - Warm parchment light mode (#FAF9F5) & warm charcoal dark mode (#191917)
 * - Terracotta clay accent (#C15F3C light / #D97757 dark)
 * - Editorial serif headings paired with crisp humanist sans controls
 * - Subtle 1dp hairline borders instead of heavy shadows or neon glows
 */
data class BolKeyPalette(
    val isDark: Boolean,
    val bgPrimary: Int,
    val bgSurface: Int,
    val bgSubtle: Int,
    val border: Int,
    val accent: Int,
    val accentSoft: Int,
    val recording: Int,
    val processing: Int,
    val textPrimary: Int,
    val textSecondary: Int,
    val textMuted: Int,
    val keyboardBg: Int,
    val keyChar: Int,
    val keyFunc: Int,
    val keyPressed: Int,
    val onAccent: Int,
) {
    val serifRegular: Typeface get() = Typeface.create(Typeface.SERIF, Typeface.NORMAL)
    val serifMedium: Typeface get() = Typeface.create(Typeface.SERIF, Typeface.BOLD)
    val sansRegular: Typeface get() = Typeface.create("sans-serif", Typeface.NORMAL)
    val sansMedium: Typeface get() = Typeface.create("sans-serif-medium", Typeface.NORMAL)

    fun rounded(
        fill: Int,
        radiusPx: Float,
        strokeColor: Int = Color.TRANSPARENT,
        strokeWidthPx: Int = 0,
    ): GradientDrawable = GradientDrawable().apply {
        cornerRadius = radiusPx
        setColor(fill)
        if (strokeWidthPx > 0 && strokeColor != Color.TRANSPARENT) {
            setStroke(strokeWidthPx, strokeColor)
        }
    }

    fun keyDrawable(normalFill: Int, radiusPx: Float, strokePx: Int): StateListDrawable =
        StateListDrawable().apply {
            addState(
                intArrayOf(android.R.attr.state_pressed),
                rounded(keyPressed, radiusPx, border, strokePx),
            )
            addState(
                intArrayOf(),
                rounded(normalFill, radiusPx, border, strokePx),
            )
        }

    companion object {
        fun of(context: Context): BolKeyPalette {
            val nightMode = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
            return if (nightMode == Configuration.UI_MODE_NIGHT_YES) DARK else LIGHT
        }

        val LIGHT = BolKeyPalette(
            isDark = false,
            bgPrimary = Color.parseColor("#FAF9F5"),
            bgSurface = Color.parseColor("#FFFFFF"),
            bgSubtle = Color.parseColor("#F2EFE7"),
            border = Color.parseColor("#E5E1D6"),
            accent = Color.parseColor("#C15F3C"),
            accentSoft = Color.parseColor("#F5E5DD"),
            recording = Color.parseColor("#C94A4A"),
            processing = Color.parseColor("#B87D2B"),
            textPrimary = Color.parseColor("#1F1E1C"),
            textSecondary = Color.parseColor("#68645C"),
            textMuted = Color.parseColor("#928D83"),
            keyboardBg = Color.parseColor("#ECE9E0"),
            keyChar = Color.parseColor("#FFFFFF"),
            keyFunc = Color.parseColor("#DDD9CE"),
            keyPressed = Color.parseColor("#D2CEC2"),
            onAccent = Color.parseColor("#FFFFFF"),
        )

        val DARK = BolKeyPalette(
            isDark = true,
            bgPrimary = Color.parseColor("#191917"),
            bgSurface = Color.parseColor("#232320"),
            bgSubtle = Color.parseColor("#2B2A26"),
            border = Color.parseColor("#363530"),
            accent = Color.parseColor("#D97757"),
            accentSoft = Color.parseColor("#35241E"),
            recording = Color.parseColor("#E05A5A"),
            processing = Color.parseColor("#D69A42"),
            textPrimary = Color.parseColor("#EEEDE8"),
            textSecondary = Color.parseColor("#A8A49B"),
            textMuted = Color.parseColor("#7D7970"),
            keyboardBg = Color.parseColor("#191917"),
            keyChar = Color.parseColor("#2C2B27"),
            keyFunc = Color.parseColor("#21201D"),
            keyPressed = Color.parseColor("#3B3A34"),
            onAccent = Color.parseColor("#FFFFFF"),
        )
    }
}
