package com.hobang.cardash.core

import android.annotation.SuppressLint
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.animation.DecelerateInterpolator

/**
 * Bộ hiệu ứng siêu nhẹ chạy thuần GPU (scale / alpha / translation) và phản hồi rung khẽ.
 * Tự động bỏ qua animation khi máy đang ở chế độ Máy Yếu (LITE) để đảm bảo 0% giật lag.
 */
object UiEffects {

    private val easeOut = DecelerateInterpolator(1.6f)

    fun hapticTap(view: View, enabled: Boolean) {
        if (!enabled) return
        view.performHapticFeedback(
            HapticFeedbackConstants.KEYBOARD_TAP,
            HapticFeedbackConstants.FLAG_IGNORE_GLOBAL_SETTING
        )
    }

    /**
     * Hiệu ứng nhấn lún lò xo nhẹ (0.93x -> 1.0x trong 110ms) tạo cảm giác chạm "đã tay" như CarPlay.
     */
    @SuppressLint("ClickableViewAccessibility")
    fun attachSpringTouch(view: View, animationsEnabled: Boolean, hapticEnabled: Boolean) {
        view.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    hapticTap(v, hapticEnabled)
                    if (animationsEnabled) {
                        v.animate()
                            .scaleX(0.93f)
                            .scaleY(0.93f)
                            .setDuration(90L)
                            .setInterpolator(easeOut)
                            .start()
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (animationsEnabled) {
                        v.animate()
                            .scaleX(1f)
                            .scaleY(1f)
                            .setDuration(130L)
                            .setInterpolator(easeOut)
                            .start()
                    }
                }
            }
            false // Vẫn cho phép OnClickListener hoạt động bình thường
        }
    }

    /**
     * Hiệu ứng trượt mượt ngắn khi đổi kiểu chia ô hoặc phóng to/thu nhỏ.
     */
    fun pulsePaneTransition(view: View, animationsEnabled: Boolean) {
        if (!animationsEnabled) return
        view.alpha = 0.82f
        view.scaleX = 0.97f
        view.scaleY = 0.97f
        view.animate()
            .alpha(1f)
            .scaleX(1f)
            .scaleY(1f)
            .setDuration(180L)
            .setInterpolator(easeOut)
            .start()
    }
}
