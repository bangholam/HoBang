package com.hobang.cardash.ui

import android.animation.ObjectAnimator
import android.animation.ValueAnimator
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import com.hobang.cardash.R
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.UpdateChecker

/**
 * Màn hình khởi động HoBang v1.3:
 * Logo trượt nhẹ lên + vệt sáng xanh quét ngang qua chữ "HoBang" + thanh tải mượt.
 * (Tự bỏ qua hiệu ứng nặng khi đang ở chế độ Máy Yếu LITE).
 */
class SplashActivity : AppCompatActivity() {

    private val handler = Handler(Looper.getMainLooper())
    private var navigated = false
    private var barAnimator: ValueAnimator? = null
    private var shimmerAnimator: ObjectAnimator? = null

    private val goToDashboardRunnable = Runnable { openDashboard() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val prefs = AppPrefs(this)
        val palette = prefs.currentPalette()
        val animate = prefs.animationsEnabled
        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(palette.bg)
            setPadding(dp(28), dp(28), dp(28), dp(28))
            setOnClickListener { openDashboard() }
        }

        // Logo trong khung tinh tế
        val logoContainer = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                setColor(if (palette.isLight) Color.parseColor("#FFFFFF") else Color.parseColor("#111726"))
                cornerRadius = dp(24).toFloat()
                setStroke(dp(1), if (palette.isLight) Color.parseColor("#CBD5E1") else Color.parseColor("#1E3A6D"))
            }
            setPadding(dp(10), dp(10), dp(10), dp(10))
            layoutParams = LinearLayout.LayoutParams(dp(96), dp(96)).apply {
                bottomMargin = dp(20)
            }
        }
        logoContainer.addView(ImageView(this).apply {
            setImageResource(R.drawable.ic_hobang_logo)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        })

        // Khung chữ "HoBang" kèm dải quét sáng (Shimmer sweep thuần GPU)
        val titleWrap = FrameLayout(this).apply {
            clipChildren = true
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        val titleView = TextView(this).apply {
            text = getString(R.string.app_name) // "HoBang"
            setTextColor(palette.textPrimary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 44f)
            typeface = Typeface.create("sans-serif-light", Typeface.BOLD)
            letterSpacing = 0.16f
            gravity = Gravity.CENTER
            setPadding(dp(12), 0, dp(12), 0)
        }
        titleWrap.addView(titleView)

        val shimmerBeam = View(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.TRANSPARENT, Color.parseColor("#5560A5FA"), Color.TRANSPARENT)
            )
            layoutParams = FrameLayout.LayoutParams(dp(64), dp(54))
            visibility = if (animate) View.VISIBLE else View.GONE
        }
        titleWrap.addView(shimmerBeam)

        val glowLine = View(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.TRANSPARENT, palette.accent, Color.TRANSPARENT)
            )
            layoutParams = LinearLayout.LayoutParams(dp(210), dp(2)).apply {
                topMargin = dp(10)
                bottomMargin = dp(10)
            }
        }

        val subtitleView = TextView(this).apply {
            text = "CAR COCKPIT  •  SIÊU NHẸ"
            setTextColor(palette.textSecondary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.18f
            gravity = Gravity.CENTER
        }

        val trackW = dp(164)
        val progressTrack = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                setColor(palette.border)
                cornerRadius = dp(2).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(trackW, dp(3)).apply {
                topMargin = dp(24)
            }
        }
        val progressFill = View(this).apply {
            background = GradientDrawable().apply {
                setColor(palette.accent)
                cornerRadius = dp(2).toFloat()
            }
            layoutParams = FrameLayout.LayoutParams(dp(20), FrameLayout.LayoutParams.MATCH_PARENT)
        }
        progressTrack.addView(progressFill)

        val statusLabel = TextView(this).apply {
            val modeTxt = if (palette.isLight) "Ban ngày" else "Ban đêm"
            val ver = UpdateChecker.getCurrentVersionName(this@SplashActivity)
            text = if (prefs.isLowRamActive) {
                "LITE MODE • RAM ${prefs.deviceRamMB} MB • $modeTxt"
            } else {
                "v$ver • $modeTxt"
            }
            setTextColor(if (prefs.isLowRamActive) palette.accentGreen else palette.textSecondary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
            letterSpacing = 0.08f
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(12) }
        }

        root.addView(logoContainer)
        root.addView(titleWrap)
        root.addView(glowLine)
        root.addView(subtitleView)
        root.addView(progressTrack)
        root.addView(statusLabel)

        setContentView(root)

        if (animate) {
            // Hiệu ứng trượt nhẹ + hiện dần của Logo và Chữ HoBang
            logoContainer.alpha = 0f
            logoContainer.translationY = dp(20).toFloat()
            logoContainer.animate()
                .alpha(1f)
                .translationY(0f)
                .setDuration(420L)
                .setInterpolator(DecelerateInterpolator())
                .start()

            titleWrap.alpha = 0f
            titleWrap.translationY = dp(12).toFloat()
            titleWrap.animate()
                .alpha(1f)
                .translationY(0f)
                .setStartDelay(120L)
                .setDuration(420L)
                .setInterpolator(DecelerateInterpolator())
                .start()

            // Hiệu ứng vệt sáng quét ngang chữ HoBang
            shimmerAnimator = ObjectAnimator.ofFloat(
                shimmerBeam,
                View.TRANSLATION_X,
                -dp(80).toFloat(),
                dp(250).toFloat()
            ).apply {
                startDelay = 300L
                duration = 950L
                interpolator = DecelerateInterpolator()
                start()
            }

            barAnimator = ValueAnimator.ofInt(dp(18), trackW).apply {
                duration = 1350L
                interpolator = DecelerateInterpolator()
                addUpdateListener { anim ->
                    val lp = progressFill.layoutParams
                    lp.width = anim.animatedValue as Int
                    progressFill.layoutParams = lp
                }
                start()
            }
        } else {
            progressFill.layoutParams = FrameLayout.LayoutParams(trackW, FrameLayout.LayoutParams.MATCH_PARENT)
        }

        handler.postDelayed(goToDashboardRunnable, 1550L)
    }

    private fun openDashboard() {
        if (navigated) return
        navigated = true
        barAnimator?.cancel()
        shimmerAnimator?.cancel()
        handler.removeCallbacks(goToDashboardRunnable)
        val intent = Intent(this, DashboardActivity::class.java).apply {
            putExtra(DashboardActivity.EXTRA_FROM_SPLASH, true)
        }
        startActivity(intent)
        overridePendingTransition(android.R.anim.fade_in, android.R.anim.fade_out)
        finish()
    }

    override fun onDestroy() {
        barAnimator?.cancel()
        shimmerAnimator?.cancel()
        handler.removeCallbacks(goToDashboardRunnable)
        super.onDestroy()
    }
}
