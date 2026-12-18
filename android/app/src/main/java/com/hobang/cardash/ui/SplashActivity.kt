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
import android.view.animation.LinearInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.hobang.cardash.R
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.UpdateChecker

/**
 * Màn hình chờ thương hiệu HoBang v1.6.26 (Đồng bộ 100% với bản iOS CarPlay):
 * - Cố định bắt buộc 6.0 giây (không thể tắt, không thể bỏ qua khi chạm).
 * - Hiển thị Logo thương hiệu Đồng Hồ Hiệp Anh (Hình 2) + chữ "HoBang" ánh vàng kim
 *   + thanh loading vàng kim chạy mượt 5 giai đoạn 0% -> 32% -> 58% -> 82% -> 96% -> 100%.
 */
class SplashActivity : AppCompatActivity() {

    private val handler = Handler(Looper.getMainLooper())
    private var navigated = false
    private val animators = ArrayList<ValueAnimator>()
    private var shimmerAnimator: ObjectAnimator? = null

    private val goToDashboardRunnable = Runnable { openDashboard() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Ẩn thanh trạng thái cho màn hình chờ sang trọng toàn màn hình
        try {
            val controller = WindowCompat.getInsetsController(window, window.decorView)
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(WindowInsetsCompat.Type.systemBars())
        } catch (_: Exception) {}

        val prefs = AppPrefs(this)
        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        val bgDark = Color.parseColor("#07090F")
        val goldBright = Color.parseColor("#F5DF9A")
        val goldMid = Color.parseColor("#D4AF37")
        val goldSub = Color.parseColor("#B8A46B")

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(bgDark)
            setPadding(dp(28), dp(24), dp(28), dp(24))
            // Không gắn onClickListener để giữ bắt buộc đủ 6.0 giây thương hiệu
        }

        // Hình 2: Logo thương hiệu "ĐỒNG HỒ HIỆP ANH - UY TÍN LÀM NÊN THƯƠNG HIỆU"
        val screenW = resources.displayMetrics.widthPixels
        val screenH = resources.displayMetrics.heightPixels
        val logoW = minOf((screenW * 0.72f).toInt(), dp(360))
        val logoH = minOf((screenH * 0.36f).toInt(), dp(210))

        val brandLogo = ImageView(this).apply {
            setImageResource(R.drawable.hobang_splash_logo)
            scaleType = ImageView.ScaleType.FIT_CENTER
            adjustViewBounds = true
            layoutParams = LinearLayout.LayoutParams(logoW, logoH).apply {
                bottomMargin = dp(14)
            }
        }

        // Tên thương hiệu "HoBang" màu vàng Champagne sang trọng
        val titleView = TextView(this).apply {
            text = getString(R.string.app_name) // "HoBang"
            setTextColor(goldBright)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 34f)
            typeface = Typeface.create("sans-serif-light", Typeface.BOLD)
            letterSpacing = 0.22f
            gravity = Gravity.CENTER
        }

        val goldGlowLine = View(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.TRANSPARENT, goldMid, goldBright, goldMid, Color.TRANSPARENT)
            )
            layoutParams = LinearLayout.LayoutParams(dp(220), dp(2)).apply {
                topMargin = dp(8)
                bottomMargin = dp(18)
            }
        }

        // Thanh loading vàng kim kèm dải ánh sáng quét ngang (GPU shimmer)
        val trackW = minOf((screenW * 0.68f).toInt(), dp(280))
        val progressTrack = FrameLayout(this).apply {
            clipChildren = true
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1FFFFFFF"))
                cornerRadius = dp(4).toFloat()
                setStroke(dp(1), Color.parseColor("#38D4AF37"))
            }
            layoutParams = LinearLayout.LayoutParams(trackW, dp(7)).apply {
                bottomMargin = dp(12)
            }
        }

        val progressFill = View(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.parseColor("#B58922"), goldMid, goldBright)
            ).apply {
                cornerRadius = dp(4).toFloat()
            }
            layoutParams = FrameLayout.LayoutParams(dp(10), FrameLayout.LayoutParams.MATCH_PARENT)
        }
        progressTrack.addView(progressFill)

        val shimmerBeam = View(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.TRANSPARENT, Color.parseColor("#AAFFF7D6"), Color.TRANSPARENT)
            )
            layoutParams = FrameLayout.LayoutParams(dp(72), FrameLayout.LayoutParams.MATCH_PARENT)
        }
        progressTrack.addView(shimmerBeam)

        val stageLabel = TextView(this).apply {
            text = "Đang khởi động HoBang • 0%"
            setTextColor(goldBright)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            letterSpacing = 0.04f
            gravity = Gravity.CENTER
        }

        val versionLabel = TextView(this).apply {
            val ver = UpdateChecker.getCurrentVersionName(this@SplashActivity)
            text = if (prefs.isLowRamActive) {
                "v$ver  •  LITE MODE (${prefs.deviceRamMB} MB RAM)"
            } else {
                "v$ver  •  CAR COCKPIT"
            }
            setTextColor(goldSub)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
            letterSpacing = 0.12f
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(10) }
        }

        root.addView(brandLogo)
        root.addView(titleView)
        root.addView(goldGlowLine)
        root.addView(progressTrack)
        root.addView(stageLabel)
        root.addView(versionLabel)

        setContentView(root)

        // Hiệu ứng hiện dần & scale nhẹ logo + tên HoBang
        brandLogo.alpha = 0f
        brandLogo.scaleX = 0.94f
        brandLogo.scaleY = 0.94f
        brandLogo.animate()
            .alpha(1f)
            .scaleX(1f)
            .scaleY(1f)
            .setDuration(650L)
            .setInterpolator(DecelerateInterpolator())
            .start()

        titleView.alpha = 0f
        titleView.translationY = dp(10).toFloat()
        titleView.animate()
            .alpha(1f)
            .translationY(0f)
            .setStartDelay(220L)
            .setDuration(550L)
            .setInterpolator(DecelerateInterpolator())
            .start()

        // Dải ánh sáng vàng quét lặp mượt trên thanh tải
        shimmerAnimator = ObjectAnimator.ofFloat(
            shimmerBeam,
            View.TRANSLATION_X,
            -dp(80).toFloat(),
            (trackW + dp(40)).toFloat()
        ).apply {
            duration = 1350L
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            start()
        }

        // 5 giai đoạn loading trải đều trong đúng 6.0 giây bắt buộc
        fun animateProgressTo(targetPct: Int, animDurationMs: Long, statusText: String) {
            stageLabel.text = statusText
            val startW = progressFill.layoutParams.width
            val endW = ((trackW * targetPct) / 100f).toInt().coerceIn(dp(8), trackW)
            val anim = ValueAnimator.ofInt(startW, endW).apply {
                duration = animDurationMs
                interpolator = DecelerateInterpolator()
                addUpdateListener { a ->
                    val lp = progressFill.layoutParams
                    lp.width = a.animatedValue as Int
                    progressFill.layoutParams = lp
                }
                start()
            }
            animators.add(anim)
        }

        handler.postDelayed({ animateProgressTo(32, 950L, "Đang khởi động HoBang • 32%") }, 250L)
        handler.postDelayed({ animateProgressTo(58, 1150L, "Đang kết nối hệ thống xe • 58%") }, 1450L)
        handler.postDelayed({ animateProgressTo(82, 1200L, "Đang tối ưu giao diện chia màn hình • 82%") }, 2800L)
        handler.postDelayed({ animateProgressTo(96, 1000L, "Đang tải ứng dụng của bạn • 96%") }, 4200L)
        handler.postDelayed({ animateProgressTo(100, 480L, "Sẵn sàng • 100%") }, 5350L)
        handler.postDelayed(goToDashboardRunnable, MANDATORY_SPLASH_MS)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Không cho hủy màn hình chờ thương hiệu bắt buộc 6 giây
    }

    private fun openDashboard() {
        if (navigated) return
        navigated = true
        for (a in animators) a.cancel()
        shimmerAnimator?.cancel()
        handler.removeCallbacksAndMessages(null)
        val intent = Intent(this, DashboardActivity::class.java).apply {
            putExtra(DashboardActivity.EXTRA_FROM_SPLASH, true)
        }
        startActivity(intent)
        overridePendingTransition(android.R.anim.fade_in, android.R.anim.fade_out)
        finish()
    }

    override fun onDestroy() {
        for (a in animators) a.cancel()
        shimmerAnimator?.cancel()
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    companion object {
        private const val MANDATORY_SPLASH_MS = 6000L
    }
}
