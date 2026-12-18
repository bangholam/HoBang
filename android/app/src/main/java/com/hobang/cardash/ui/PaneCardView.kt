package com.hobang.cardash.ui

import android.content.Context
import android.graphics.Color
import android.graphics.PorterDuff
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.SystemClock
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.hobang.cardash.R
import com.hobang.cardash.core.AppLauncher
import com.hobang.cardash.core.ThemePalette

class PaneCardView(
    context: Context,
    val paneIndex: Int
) : LinearLayout(context) {

    interface Listener {
        fun onPickAppRequested(paneIndex: Int)
        fun onLaunchAppRequested(paneIndex: Int, packageName: String, screenBounds: Rect)
        fun onClearAppRequested(paneIndex: Int)
        fun onCycleScaleRequested(paneIndex: Int)
        fun onToggleFullscreenRequested(paneIndex: Int)
    }

    var listener: Listener? = null
    var assignedPackage: String? = null
        private set

    private var locked = false
    private var headerVisible = true
    private var scalePercent = 100
    private var lastHeaderTapMs = 0L
    private var currentPalette = ThemePalette.forMode(false)

    private val density = resources.displayMetrics.density
    private fun dp(v: Int): Int = (v * density).toInt()

    private val headerBar: LinearLayout
    private val activeDot: View
    private val headerTitle: TextView
    private val scaleBtn: TextView
    private val pickBtn: ImageView
    private val expandBtn: ImageView
    private val clearBtn: ImageView

    private val bodyContainer: FrameLayout
    private val floatingCloseBtn: ImageView
    private val emptyBox: LinearLayout
    private val emptyPlusCircle: FrameLayout
    private val emptyPlusIcon: ImageView
    private val emptyLabel: TextView

    private val appContentBox: LinearLayout
    private val appIconView: ImageView
    private val appNameView: TextView
    private val appHintView: TextView

    init {
        orientation = VERTICAL
        clipToOutline = true

        // Thanh tiêu đề mảnh tinh tế (32dp), chạm đúp để phóng to/thu nhỏ nhanh
        headerBar = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(3), dp(8), dp(3))
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, dp(32))
            setOnClickListener {
                val now = SystemClock.elapsedRealtime()
                if (now - lastHeaderTapMs <= 360L) {
                    lastHeaderTapMs = 0L
                    listener?.onToggleFullscreenRequested(paneIndex)
                } else {
                    lastHeaderTapMs = now
                }
            }
        }

        // Chấm tròn màu nhấn nhỏ ở ô chính (Ô 1)
        activeDot = View(context).apply {
            layoutParams = LayoutParams(dp(6), dp(6)).apply {
                marginEnd = dp(7)
            }
        }

        headerTitle = TextView(context).apply {
            text = "Ô ${paneIndex + 1}"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f)
        }

        scaleBtn = TextView(context).apply {
            text = "100%"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(7), dp(2), dp(7), dp(2))
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, dp(24)).apply {
                marginStart = dp(4)
            }
            setOnClickListener {
                if (!locked) listener?.onCycleScaleRequested(paneIndex)
            }
        }

        pickBtn = makeCircleIconBtn(R.drawable.ic_hb_apps) {
            if (!locked) listener?.onPickAppRequested(paneIndex)
        }
        expandBtn = makeCircleIconBtn(R.drawable.ic_hb_expand) {
            listener?.onToggleFullscreenRequested(paneIndex)
        }
        clearBtn = makeCircleIconBtn(R.drawable.ic_hb_close) {
            if (!locked) listener?.onClearAppRequested(paneIndex)
        }.apply {
            visibility = View.GONE
        }

        headerBar.addView(activeDot)
        headerBar.addView(headerTitle)
        headerBar.addView(scaleBtn)
        headerBar.addView(pickBtn)
        headerBar.addView(expandBtn)
        headerBar.addView(clearBtn)
        addView(headerBar)

        // Thân ô
        bodyContainer = FrameLayout(context).apply {
            layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, 0, 1f)
        }

        // Trạng thái trống thanh lịch: khung viền nét đứt mảnh + vòng tròn dấu "+"
        emptyBox = LinearLayout(context).apply {
            orientation = VERTICAL
            gravity = Gravity.CENTER
            setBackgroundResource(R.drawable.bg_empty_dashed)
            setPadding(dp(24), dp(18), dp(24), dp(18))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER
            )
            setOnClickListener {
                if (!locked) listener?.onPickAppRequested(paneIndex)
            }
        }

        emptyPlusCircle = FrameLayout(context).apply {
            layoutParams = LayoutParams(dp(44), dp(44)).apply {
                bottomMargin = dp(8)
            }
        }
        emptyPlusIcon = ImageView(context).apply {
            setImageResource(R.drawable.ic_hb_plus)
            layoutParams = FrameLayout.LayoutParams(dp(22), dp(22), Gravity.CENTER)
        }
        emptyPlusCircle.addView(emptyPlusIcon)

        emptyLabel = TextView(context).apply {
            text = "Thêm ứng dụng"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            gravity = Gravity.CENTER
        }
        emptyBox.addView(emptyPlusCircle)
        emptyBox.addView(emptyLabel)

        // Nội dung app đã chọn
        appContentBox = LinearLayout(context).apply {
            orientation = VERTICAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            setPadding(dp(12), dp(12), dp(12), dp(12))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            setOnClickListener {
                val pkg = assignedPackage ?: return@setOnClickListener
                listener?.onLaunchAppRequested(paneIndex, pkg, computeScreenRect())
            }
            setOnLongClickListener {
                if (!locked) {
                    listener?.onPickAppRequested(paneIndex)
                    true
                } else false
            }
        }

        appIconView = ImageView(context).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            layoutParams = LayoutParams(dp(58), dp(58)).apply {
                bottomMargin = dp(10)
            }
        }

        appNameView = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }

        appHintView = TextView(context).apply {
            text = "Chạm để mở ứng dụng"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            gravity = Gravity.CENTER
            layoutParams = LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(4)
            }
        }

        appContentBox.addView(appIconView)
        appContentBox.addView(appNameView)
        appContentBox.addView(appHintView)

        // Nút ✕ nổi góc phải trên ô khi người dùng tắt thanh tiêu đề ô
        floatingCloseBtn = ImageView(context).apply {
            setImageResource(R.drawable.ic_hb_close)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(dp(7), dp(7), dp(7), dp(7))
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(dp(28), dp(28), Gravity.TOP or Gravity.END).apply {
                topMargin = dp(8)
                marginEnd = dp(8)
            }
            setOnClickListener {
                if (!locked) listener?.onClearAppRequested(paneIndex)
            }
        }

        bodyContainer.addView(emptyBox)
        bodyContainer.addView(appContentBox)
        bodyContainer.addView(floatingCloseBtn)
        addView(bodyContainer)

        applyPalette(currentPalette)
    }

    private fun makeCircleIconBtn(resId: Int, onClick: () -> Unit): ImageView {
        return ImageView(context).apply {
            setImageResource(resId)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(dp(5), dp(5), dp(5), dp(5))
            layoutParams = LayoutParams(dp(24), dp(24)).apply {
                marginStart = dp(5)
            }
            setOnClickListener { onClick() }
        }
    }

    private fun makeCircleBg(color: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(color)
        }
    }

    fun applyPalette(palette: ThemePalette) {
        currentPalette = palette
        val borderCol = if (paneIndex == 0) palette.accent else palette.border
        val borderWidth = dp(1)
        val surfaceTranslucent = if (palette.isLight) {
            Color.argb(188, Color.red(palette.surface), Color.green(palette.surface), Color.blue(palette.surface))
        } else {
            Color.argb(122, Color.red(palette.surface), Color.green(palette.surface), Color.blue(palette.surface))
        }
        val headerTranslucent = if (palette.isLight) {
            Color.argb(205, Color.red(palette.surfaceAlt), Color.green(palette.surfaceAlt), Color.blue(palette.surfaceAlt))
        } else {
            Color.argb(156, Color.red(palette.surfaceAlt), Color.green(palette.surfaceAlt), Color.blue(palette.surfaceAlt))
        }
        background = GradientDrawable().apply {
            setColor(surfaceTranslucent)
            cornerRadius = dp(16).toFloat()
            setStroke(borderWidth, borderCol)
        }

        headerBar.setBackgroundColor(headerTranslucent)
        activeDot.background = makeCircleBg(if (paneIndex == 0) palette.accent else palette.textSecondary)
        headerTitle.setTextColor(palette.textPrimary)

        scaleBtn.background = GradientDrawable().apply {
            setColor(palette.pillBg)
            cornerRadius = dp(12).toFloat()
        }
        scaleBtn.setTextColor(palette.textSecondary)

        val circleBg = palette.pillBg
        pickBtn.background = makeCircleBg(circleBg)
        pickBtn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)
        expandBtn.background = makeCircleBg(circleBg)
        expandBtn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)
        clearBtn.background = makeCircleBg(circleBg)
        clearBtn.setColorFilter(palette.danger, PorterDuff.Mode.SRC_IN)

        floatingCloseBtn.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(if (palette.isLight) Color.argb(215, 255, 255, 255) else Color.argb(195, 14, 18, 28))
            setStroke(dp(1), Color.argb(140, 239, 68, 68))
        }
        floatingCloseBtn.setColorFilter(Color.parseColor("#FF6B6B"), PorterDuff.Mode.SRC_IN)

        emptyPlusCircle.background = makeCircleBg(palette.pillBg)
        emptyPlusIcon.setColorFilter(palette.accent, PorterDuff.Mode.SRC_IN)
        emptyLabel.setTextColor(palette.textSecondary)

        appNameView.setTextColor(palette.textPrimary)
        appHintView.setTextColor(palette.textSecondary)
    }

    private fun updateFloatingCloseVisibility() {
        val showFloatingClose = !headerVisible && !locked && !assignedPackage.isNullOrBlank()
        floatingCloseBtn.visibility = if (showFloatingClose) View.VISIBLE else View.GONE
        if (showFloatingClose) floatingCloseBtn.bringToFront()
    }

    fun setHeaderVisible(visible: Boolean) {
        headerVisible = visible
        headerBar.visibility = if (visible) View.VISIBLE else View.GONE
        updateFloatingCloseVisibility()
    }

    fun setLocked(isLocked: Boolean) {
        locked = isLocked
        val editVis = if (isLocked) View.GONE else View.VISIBLE
        scaleBtn.visibility = editVis
        pickBtn.visibility = editVis
        clearBtn.visibility = if (!isLocked && !assignedPackage.isNullOrBlank()) View.VISIBLE else View.GONE
        updateFloatingCloseVisibility()
    }

    fun setScalePercent(percent: Int) {
        scalePercent = percent
        scaleBtn.text = "${percent}%"
        val ratio = percent / 100f
        appContentBox.scaleX = ratio
        appContentBox.scaleY = ratio
    }

    fun bindPackage(packageName: String?) {
        assignedPackage = packageName
        if (packageName.isNullOrBlank()) {
            headerTitle.text = "Ô ${paneIndex + 1}"
            clearBtn.visibility = View.GONE
            emptyBox.visibility = View.VISIBLE
            appContentBox.visibility = View.GONE
            appIconView.setImageDrawable(null)
        } else {
            val label = AppLauncher.getAppLabel(context, packageName)
            val icon = AppLauncher.getAppIcon(context, packageName)
            headerTitle.text = label
            clearBtn.visibility = if (locked) View.GONE else View.VISIBLE
            emptyBox.visibility = View.GONE
            appContentBox.visibility = View.VISIBLE
            appNameView.text = label
            appIconView.setImageDrawable(icon)
        }
        updateFloatingCloseVisibility()
    }

    fun computeScreenRect(): Rect {
        val loc = IntArray(2)
        getLocationOnScreen(loc)
        return Rect(loc[0], loc[1], loc[0] + width, loc[1] + height)
    }
}
