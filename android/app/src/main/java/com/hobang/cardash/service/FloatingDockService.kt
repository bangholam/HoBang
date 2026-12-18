package com.hobang.cardash.service

import android.animation.ValueAnimator
import android.app.Service
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.PorterDuff
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import com.hobang.cardash.R
import com.hobang.cardash.core.MediaControllerHelper
import com.hobang.cardash.ui.DashboardActivity
import kotlin.math.abs

/**
 * Nút Logo HoBang nổi (v1.6.26 — đồng bộ bản iOS):
 * - Biểu tượng vàng kim Đồng Hồ Hiệp Anh trên nền tròn viền vàng sang trọng.
 * - Tự hút từ tính về cạnh trái/phải màn hình khi thả tay.
 * - Tự làm mờ nhẹ (alpha 0.62) sau 4 giây không chạm để không che tầm nhìn bản đồ/video.
 * - Chạm 1 lần: Quay lại HoBang ngay lập tức.
 * - Nhấn giữ (480ms): Mở thanh điều khiển nhạc mini nhanh.
 */
class FloatingDockService : Service() {

    private var windowManager: WindowManager? = null
    private var containerView: LinearLayout? = null
    private var miniMediaBar: LinearLayout? = null
    private var snapAnimator: ValueAnimator? = null
    private val handler = Handler(Looper.getMainLooper())
    private var menuExpanded = false

    private val autoDimRunnable = Runnable {
        containerView?.animate()?.alpha(0.62f)?.setDuration(320L)?.start()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun resetAutoDimTimer() {
        handler.removeCallbacks(autoDimRunnable)
        containerView?.animate()?.cancel()
        containerView?.alpha = 1.0f
        handler.postDelayed(autoDimRunnable, 4000L)
    }

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            stopSelf()
            return
        }
        val wm = getSystemService(WINDOW_SERVICE) as? WindowManager ?: return
        windowManager = wm

        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        val typeFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val pillSize = dp(44)
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            typeFlag,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(10)
            y = dp(120)
        }

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        // Nút tròn Logo vàng kim HoBang
        val pill = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#EC0C101C"))
                setStroke(dp(2), Color.parseColor("#D4AF37"))
            }
            layoutParams = LinearLayout.LayoutParams(pillSize, pillSize)
        }
        pill.addView(ImageView(this).apply {
            setImageResource(R.drawable.hobang_icon_clean)
            scaleType = ImageView.ScaleType.FIT_CENTER
            setPadding(dp(7), dp(7), dp(7), dp(7))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        })

        val mediaBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#EB0F141F"))
                cornerRadius = dp(20).toFloat()
                setStroke(dp(1), Color.parseColor("#44D4AF37"))
            }
            setPadding(dp(8), dp(4), dp(8), dp(4))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                dp(40)
            ).apply { marginStart = dp(6) }
        }

        fun makeMiniIcon(resId: Int, onClick: () -> Unit): ImageView {
            return ImageView(this).apply {
                setImageResource(resId)
                setColorFilter(Color.WHITE, PorterDuff.Mode.SRC_IN)
                setPadding(dp(7), dp(7), dp(7), dp(7))
                layoutParams = LinearLayout.LayoutParams(dp(32), dp(32))
                setOnClickListener {
                    resetAutoDimTimer()
                    onClick()
                }
            }
        }

        mediaBar.addView(makeMiniIcon(R.drawable.ic_hb_prev) { MediaControllerHelper.previous(this) })
        mediaBar.addView(makeMiniIcon(R.drawable.ic_hb_play) { MediaControllerHelper.playPause(this) })
        mediaBar.addView(makeMiniIcon(R.drawable.ic_hb_next) { MediaControllerHelper.next(this) })
        mediaBar.addView(makeMiniIcon(R.drawable.ic_hb_close) {
            menuExpanded = false
            mediaBar.visibility = View.GONE
        })

        container.addView(pill)
        container.addView(mediaBar)
        miniMediaBar = mediaBar

        var initialX = 0
        var initialY = 0
        var downX = 0f
        var downY = 0f
        var moved = false
        var longPressed = false

        val longPressRunnable = Runnable {
            if (!moved) {
                longPressed = true
                menuExpanded = !menuExpanded
                mediaBar.visibility = if (menuExpanded) View.VISIBLE else View.GONE
                resetAutoDimTimer()
            }
        }

        pill.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    snapAnimator?.cancel()
                    resetAutoDimTimer()
                    v.animate().scaleX(0.92f).scaleY(0.92f).setDuration(90L).start()
                    initialX = params.x
                    initialY = params.y
                    downX = event.rawX
                    downY = event.rawY
                    moved = false
                    longPressed = false
                    handler.postDelayed(longPressRunnable, 480L)
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (abs(dx) > 10f || abs(dy) > 10f) {
                        moved = true
                        handler.removeCallbacks(longPressRunnable)
                        params.x = initialX + dx.toInt()
                        params.y = initialY + dy.toInt()
                        try {
                            wm.updateViewLayout(container, params)
                        } catch (_: Exception) {}
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    handler.removeCallbacks(longPressRunnable)
                    v.animate().scaleX(1f).scaleY(1f).setDuration(120L).start()
                    if (!moved && !longPressed) {
                        val intent = Intent(this, DashboardActivity::class.java).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
                        }
                        try {
                            startActivity(intent)
                        } catch (_: Exception) {}
                    } else if (moved) {
                        // Hút từ tính về cạnh gần nhất (trái hoặc phải)
                        val screenW = resources.displayMetrics.widthPixels
                        val margin = dp(10)
                        val curW = container.width.coerceAtLeast(pillSize)
                        val targetX = if (params.x + curW / 2 < screenW / 2) {
                            margin
                        } else {
                            (screenW - curW - margin).coerceAtLeast(margin)
                        }
                        snapAnimator = ValueAnimator.ofInt(params.x, targetX).apply {
                            duration = 240L
                            interpolator = DecelerateInterpolator()
                            addUpdateListener { anim ->
                                params.x = anim.animatedValue as Int
                                try {
                                    wm.updateViewLayout(container, params)
                                } catch (_: Exception) {}
                            }
                            start()
                        }
                    }
                    resetAutoDimTimer()
                    true
                }
                else -> false
            }
        }

        try {
            wm.addView(container, params)
            containerView = container
            resetAutoDimTimer()
        } catch (_: Exception) {
            stopSelf()
        }
    }

    override fun onDestroy() {
        snapAnimator?.cancel()
        handler.removeCallbacksAndMessages(null)
        try {
            containerView?.let { windowManager?.removeView(it) }
        } catch (_: Exception) {
        }
        containerView = null
        super.onDestroy()
    }
}
