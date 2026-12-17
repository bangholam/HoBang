package com.hobang.cardash.car

import android.app.Presentation
import android.content.Context
import android.graphics.Color
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.util.TypedValue
import android.view.Display
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.hobang.cardash.R
import com.hobang.cardash.core.AppLauncher
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.LayoutEngine
import com.hobang.cardash.core.LayoutMode
import com.hobang.cardash.service.NowPlayingInfo
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Giao diện HoBang được chiếu trực tiếp lên Surface của Android Auto qua VirtualDisplay.
 * - Khi mới mở trên màn hình zin ô tô: hiển thị màn hình chào "HoBang" (~1.2s) rồi vào giao diện chia ô.
 * - Tôn trọng vùng an toàn (visibleArea) của Android Auto để không bị thanh ActionStrip che khuất.
 * - Vẽ bằng View thuần + Vector Drawable -> cực nhẹ, mượt 60 FPS kể cả trên điện thoại cấu hình yếu.
 */
class HoBangCarPresentation(
    outerContext: Context,
    display: Display,
    private val prefs: AppPrefs,
    private val onPaneTapped: (paneIndex: Int, packageName: String?) -> Unit
) : Presentation(outerContext, display) {

    private lateinit var rootFrame: FrameLayout
    private lateinit var splashLayer: LinearLayout
    private lateinit var contentLayer: FrameLayout
    private lateinit var statusStrip: LinearLayout
    private lateinit var speedClockLabel: TextView
    private lateinit var nowPlayingLabel: TextView
    private lateinit var workspaceFrame: FrameLayout

    private val paneCards = ArrayList<LinearLayout>(4)
    private val paneRectsInRoot = ArrayList<Rect>(4)
    private var visibleInsets = Rect(0, 0, 0, 0)
    private var currentSpeedKmh = 0
    private var currentNowPlaying: NowPlayingInfo? = null
    private var splashDismissed = false

    private val handler = Handler(Looper.getMainLooper())
    private val clockFormat = SimpleDateFormat("HH:mm", Locale.getDefault())

    private val density: Float
        get() = context.resources.displayMetrics.density

    private fun dp(v: Int): Int = (v * density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val palette = prefs.currentPalette()
        rootFrame = FrameLayout(context).apply {
            setBackgroundColor(palette.bg)
        }

        // Lớp nội dung chia ô chính
        contentLayer = FrameLayout(context).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }

        // Thanh thông tin siêu mỏng ở mép dưới (Đồng hồ + Tốc độ GPS + Bài đang phát)
        statusStrip = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }

        speedClockLabel = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.DEFAULT_BOLD
        }

        nowPlayingLabel = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            gravity = Gravity.END
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(12)
            }
        }

        statusStrip.addView(speedClockLabel)
        statusStrip.addView(nowPlayingLabel)

        workspaceFrame = FrameLayout(context)
        for (i in 0 until 4) {
            val card = buildPaneCard(i)
            card.visibility = View.GONE
            paneCards.add(card)
            workspaceFrame.addView(card)
        }

        contentLayer.addView(workspaceFrame)
        contentLayer.addView(statusStrip)
        rootFrame.addView(contentLayer)

        // Lớp màn hình chào "HoBang" khi vừa mở trên màn hình zin ô tô
        splashLayer = buildSplashLayer()
        rootFrame.addView(splashLayer)

        setContentView(rootFrame)
        refreshUi()

        // Hiện màn hình chào HoBang 1.2 giây rồi chuyển mượt vào bảng chia ô
        handler.postDelayed({
            dismissSplash()
        }, 1200L)
    }

    private fun buildSplashLayer(): LinearLayout {
        val palette = prefs.currentPalette()
        return LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(palette.bg)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )

            addView(ImageView(context).apply {
                setImageResource(R.drawable.ic_hobang_logo)
                layoutParams = LinearLayout.LayoutParams(dp(72), dp(72)).apply {
                    bottomMargin = dp(12)
                }
            })

            addView(TextView(context).apply {
                text = "HoBang"
                setTextColor(palette.textPrimary)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 36f)
                typeface = Typeface.create("sans-serif-light", Typeface.BOLD)
                letterSpacing = 0.16f
                gravity = Gravity.CENTER
            })

            addView(View(context).apply {
                background = GradientDrawable(
                    GradientDrawable.Orientation.LEFT_RIGHT,
                    intArrayOf(Color.TRANSPARENT, palette.accent, Color.TRANSPARENT)
                )
                layoutParams = LinearLayout.LayoutParams(dp(180), dp(2)).apply {
                    topMargin = dp(8)
                    bottomMargin = dp(8)
                }
            })

            addView(TextView(context).apply {
                text = "ANDROID AUTO  •  CAR COCKPIT"
                setTextColor(palette.textSecondary)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                typeface = Typeface.DEFAULT_BOLD
                letterSpacing = 0.14f
                gravity = Gravity.CENTER
            })
        }
    }

    private fun buildPaneCard(index: Int): LinearLayout {
        return LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(10), dp(12), dp(10))

            addView(ImageView(context).apply {
                id = 3001
                scaleType = ImageView.ScaleType.FIT_CENTER
                layoutParams = LinearLayout.LayoutParams(dp(48), dp(48)).apply {
                    bottomMargin = dp(8)
                }
            })

            addView(TextView(context).apply {
                id = 3002
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            })

            addView(TextView(context).apply {
                id = 3003
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                gravity = Gravity.CENTER
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { topMargin = dp(4) }
            })
        }
    }

    fun dismissSplash() {
        if (splashDismissed) return
        splashDismissed = true
        splashLayer.visibility = View.GONE
    }

    fun updateVisibleArea(visibleArea: Rect, totalW: Int, totalH: Int) {
        if (visibleArea.width() > 0 && visibleArea.height() > 0) {
            visibleInsets = Rect(
                visibleArea.left.coerceAtLeast(0),
                visibleArea.top.coerceAtLeast(0),
                (totalW - visibleArea.right).coerceAtLeast(0),
                (totalH - visibleArea.bottom).coerceAtLeast(0)
            )
            refreshUi()
        }
    }

    fun updateSpeed(kmh: Int) {
        currentSpeedKmh = kmh
        updateStatusBarText()
    }

    fun updateNowPlaying(info: NowPlayingInfo?) {
        currentNowPlaying = info
        updateStatusBarText()
    }

    private fun updateStatusBarText() {
        if (!::speedClockLabel.isInitialized) return
        val palette = prefs.currentPalette()
        val speedPart = if (prefs.showGpsSpeed) "  •  $currentSpeedKmh km/h" else ""
        val litePart = if (prefs.isLowRamActive) "  •  LITE" else ""
        speedClockLabel.text = "${clockFormat.format(Date())}$speedPart$litePart"
        speedClockLabel.setTextColor(
            if (currentSpeedKmh >= 80) Color.parseColor("#F59E0B") else palette.textPrimary
        )

        val np = currentNowPlaying
        nowPlayingLabel.text = if (prefs.showNowPlayingBar && np != null && np.title.isNotBlank()) {
            val artist = if (np.artist.isNotBlank()) " • ${np.artist}" else ""
            "♪ ${np.title}$artist"
        } else {
            "HoBang • ${activeLayoutMode().displayName}"
        }
        nowPlayingLabel.setTextColor(palette.textSecondary)
    }

    private fun activeLayoutMode(): LayoutMode {
        val current = prefs.layoutMode
        val maxPanes = prefs.effectiveMaxPanes
        return if (current.paneCount <= maxPanes) current
        else if (maxPanes <= 1) LayoutMode.SINGLE_FULL else LayoutMode.SPLIT_HORIZONTAL
    }

    fun refreshUi() {
        if (!::rootFrame.isInitialized) return
        val palette = prefs.currentPalette()
        rootFrame.setBackgroundColor(palette.bg)
        contentLayer.setBackgroundColor(palette.bg)
        statusStrip.setBackgroundColor(palette.dockBg)
        updateStatusBarText()

        val displayMetrics = context.resources.displayMetrics
        val totalW = displayMetrics.widthPixels.coerceAtLeast(320)
        val totalH = displayMetrics.heightPixels.coerceAtLeast(200)

        val leftPad = visibleInsets.left + dp(8)
        val topPad = visibleInsets.top + dp(8)
        val rightPad = visibleInsets.right + dp(8)
        val bottomBarH = dp(32)
        val bottomPad = visibleInsets.bottom + bottomBarH + dp(6)

        statusStrip.layoutParams = FrameLayout.LayoutParams(
            (totalW - visibleInsets.left - visibleInsets.right).coerceAtLeast(100),
            bottomBarH
        ).apply {
            leftMargin = visibleInsets.left
            topMargin = (totalH - visibleInsets.bottom - bottomBarH).coerceAtLeast(0)
        }

        val wsW = (totalW - leftPad - rightPad).coerceAtLeast(120)
        val wsH = (totalH - topPad - bottomPad).coerceAtLeast(100)
        workspaceFrame.layoutParams = FrameLayout.LayoutParams(wsW, wsH).apply {
            leftMargin = leftPad
            topMargin = topPad
        }

        val mode = activeLayoutMode()
        val computed = LayoutEngine.compute(
            mode = mode,
            bounds = Rect(0, 0, wsW, wsH),
            primaryRatio = prefs.primarySplitRatio,
            secondaryRatio = prefs.secondarySplitRatio,
            gapPx = dp(8),
            dividerHitSlopPx = dp(8)
        )

        paneRectsInRoot.clear()

        for (i in 0 until 4) {
            val card = paneCards[i]
            if (i < computed.paneRects.size) {
                val r = computed.paneRects[i]
                card.visibility = View.VISIBLE
                card.layoutParams = FrameLayout.LayoutParams(r.width(), r.height()).apply {
                    leftMargin = r.left
                    topMargin = r.top
                }
                paneRectsInRoot.add(Rect(leftPad + r.left, topPad + r.top, leftPad + r.right, topPad + r.bottom))

                val borderCol = if (i == 0) palette.accent else palette.border
                card.background = GradientDrawable().apply {
                    setColor(palette.surface)
                    cornerRadius = dp(16).toFloat()
                    setStroke(dp(1), borderCol)
                }

                val pkg = prefs.getPanePackage(i)
                val iconView = card.findViewById<ImageView>(3001)
                val titleView = card.findViewById<TextView>(3002)
                val subView = card.findViewById<TextView>(3003)

                if (pkg.isNullOrBlank()) {
                    iconView.setImageResource(R.drawable.ic_hb_plus)
                    titleView.text = "Ô ${i + 1} (Trống)"
                    titleView.setTextColor(palette.textSecondary)
                    subView.text = "Chạm để chọn ứng dụng"
                    subView.setTextColor(palette.accent)
                } else {
                    iconView.setImageDrawable(AppLauncher.getAppIcon(context, pkg))
                    titleView.text = AppLauncher.getAppLabel(context, pkg)
                    titleView.setTextColor(palette.textPrimary)
                    val scalePct = prefs.getPaneScalePercent(i)
                    subView.text = "Ô ${i + 1} • Tỉ lệ $scalePct% • Chạm để mở"
                    subView.setTextColor(palette.textSecondary)
                }
            } else {
                card.visibility = View.GONE
            }
        }
    }

    /**
     * Xử lý tọa độ chạm từ SurfaceCallback.onClick(x, y) trên màn hình zin ô tô.
     */
    fun handleSurfaceClick(x: Float, y: Float) {
        if (!splashDismissed) {
            dismissSplash()
            return
        }
        val ix = x.toInt()
        val iy = y.toInt()
        for (i in paneRectsInRoot.indices) {
            if (paneRectsInRoot[i].contains(ix, iy)) {
                onPaneTapped(i, prefs.getPanePackage(i))
                return
            }
        }
    }

    /**
     * Xử lý kéo ngang/dọc trên màn hình ô tô để chỉnh tỷ lệ chia ô trực tiếp.
     */
    fun handleSurfaceScroll(distanceX: Float, distanceY: Float) {
        if (prefs.layoutLocked) return
        val mode = activeLayoutMode()
        if (mode == LayoutMode.SINGLE_FULL) return

        val isVerticalSplit = (mode == LayoutMode.SPLIT_TOP_BOTTOM || mode == LayoutMode.TRIPLE_TOP_MAIN)
        val delta = if (isVerticalSplit) (-distanceY / 900f) else (-distanceX / 1200f)
        if (kotlin.math.abs(delta) > 0.004f) {
            prefs.primarySplitRatio = (prefs.primarySplitRatio + delta).coerceIn(0.25f, 0.75f)
            refreshUi()
        }
    }

    override fun dismiss() {
        handler.removeCallbacksAndMessages(null)
        super.dismiss()
    }
}
