package com.hobang.cardash.car

import android.animation.ValueAnimator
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
import android.view.animation.DecelerateInterpolator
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
 * Giao diện HoBang v1.6.26 chiếu trực tiếp lên màn hình zin Android Auto qua VirtualDisplay:
 * - Màn hình chờ thương hiệu Đồng Hồ Hiệp Anh (Hình 2) bắt buộc 6.0 giây kèm thanh loading vàng kim 0% -> 100%.
 * - Hỗ trợ ảnh nền mặc định tím-indigo hoặc ảnh nền cá nhân từ thư viện ảnh + ô chia trong mờ tinh tế.
 * - Thanh trạng thái trong suốt hoặc nền đậm đồng bộ theo cài đặt Dock.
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
    private lateinit var wallpaperView: ImageView
    private lateinit var wallpaperDimView: View
    private lateinit var statusStrip: LinearLayout
    private lateinit var speedClockLabel: TextView
    private lateinit var nowPlayingLabel: TextView
    private lateinit var workspaceFrame: FrameLayout

    private var splashProgressFill: View? = null
    private var splashStageLabel: TextView? = null
    private var splashTrackW: Int = 240
    private val splashAnimators = ArrayList<ValueAnimator>()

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

        contentLayer = FrameLayout(context).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }

        // Ảnh nền mặc định / cá nhân đằng sau toàn bộ khung chia màn hình
        wallpaperView = ImageView(context).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }
        wallpaperDimView = View(context).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }
        contentLayer.addView(wallpaperView)
        contentLayer.addView(wallpaperDimView)

        // Thanh thông tin siêu mảnh ở mép dưới (Đồng hồ + Tốc độ GPS + Bài đang phát)
        statusStrip = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(3), dp(12), dp(3))
        }

        speedClockLabel = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            typeface = Typeface.DEFAULT_BOLD
        }

        nowPlayingLabel = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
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

        // Màn hình chờ thương hiệu bắt buộc 6.0 giây trên màn hình ô tô
        splashLayer = buildSplashLayer()
        rootFrame.addView(splashLayer)

        setContentView(rootFrame)
        refreshUi()
        startMandatorySplashSequence()
    }

    private fun buildSplashLayer(): LinearLayout {
        val bgDark = Color.parseColor("#07090F")
        val goldBright = Color.parseColor("#F5DF9A")
        val goldMid = Color.parseColor("#D4AF37")
        splashTrackW = dp(240)

        return LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(bgDark)
            setPadding(dp(24), dp(16), dp(24), dp(16))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )

            addView(ImageView(context).apply {
                setImageResource(R.drawable.hobang_splash_logo)
                scaleType = ImageView.ScaleType.FIT_CENTER
                adjustViewBounds = true
                layoutParams = LinearLayout.LayoutParams(dp(260), dp(136)).apply {
                    bottomMargin = dp(8)
                }
            })

            addView(TextView(context).apply {
                text = "HoBang"
                setTextColor(goldBright)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 28f)
                typeface = Typeface.create("sans-serif-light", Typeface.BOLD)
                letterSpacing = 0.2f
                gravity = Gravity.CENTER
            })

            addView(View(context).apply {
                background = GradientDrawable(
                    GradientDrawable.Orientation.LEFT_RIGHT,
                    intArrayOf(Color.TRANSPARENT, goldMid, goldBright, goldMid, Color.TRANSPARENT)
                )
                layoutParams = LinearLayout.LayoutParams(dp(180), dp(2)).apply {
                    topMargin = dp(6)
                    bottomMargin = dp(12)
                }
            })

            val track = FrameLayout(context).apply {
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#22FFFFFF"))
                    cornerRadius = dp(4).toFloat()
                    setStroke(dp(1), Color.parseColor("#40D4AF37"))
                }
                layoutParams = LinearLayout.LayoutParams(splashTrackW, dp(6)).apply {
                    bottomMargin = dp(8)
                }
            }
            val fill = View(context).apply {
                background = GradientDrawable(
                    GradientDrawable.Orientation.LEFT_RIGHT,
                    intArrayOf(Color.parseColor("#B58922"), goldMid, goldBright)
                ).apply {
                    cornerRadius = dp(4).toFloat()
                }
                layoutParams = FrameLayout.LayoutParams(dp(8), FrameLayout.LayoutParams.MATCH_PARENT)
            }
            track.addView(fill)
            splashProgressFill = fill
            addView(track)

            val label = TextView(context).apply {
                text = "Đang khởi động HoBang • 0%"
                setTextColor(goldBright)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                gravity = Gravity.CENTER
            }
            splashStageLabel = label
            addView(label)
        }
    }

    private fun startMandatorySplashSequence() {
        fun animateTo(pct: Int, durationMs: Long, text: String) {
            splashStageLabel?.text = text
            val fill = splashProgressFill ?: return
            val startW = fill.layoutParams.width
            val endW = ((splashTrackW * pct) / 100f).toInt().coerceIn(dp(8), splashTrackW)
            val anim = ValueAnimator.ofInt(startW, endW).apply {
                duration = durationMs
                interpolator = DecelerateInterpolator()
                addUpdateListener { a ->
                    val lp = fill.layoutParams
                    lp.width = a.animatedValue as Int
                    fill.layoutParams = lp
                }
                start()
            }
            splashAnimators.add(anim)
        }

        handler.postDelayed({ animateTo(32, 950L, "Đang khởi động HoBang • 32%") }, 250L)
        handler.postDelayed({ animateTo(58, 1150L, "Đang kết nối hệ thống xe • 58%") }, 1450L)
        handler.postDelayed({ animateTo(82, 1200L, "Đang tối ưu giao diện chia màn hình • 82%") }, 2800L)
        handler.postDelayed({ animateTo(96, 1000L, "Đang tải ứng dụng của bạn • 96%") }, 4200L)
        handler.postDelayed({ animateTo(100, 480L, "Sẵn sàng • 100%") }, 5350L)
        handler.postDelayed({ dismissSplash() }, 6000L)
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
        for (a in splashAnimators) a.cancel()
        splashAnimators.clear()
        splashLayer.animate()
            .alpha(0f)
            .setDuration(280L)
            .withEndAction { splashLayer.visibility = View.GONE }
            .start()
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

        val displayMetrics = context.resources.displayMetrics
        val totalW = displayMetrics.widthPixels.coerceAtLeast(320)
        val totalH = displayMetrics.heightPixels.coerceAtLeast(200)

        // Cập nhật ảnh nền mặc định / cá nhân
        val wp = prefs.loadWallpaperBitmap(totalW, totalH)
        wallpaperView.setImageBitmap(wp)
        val dimAlpha = if (prefs.hasActiveCustomWallpaper()) {
            (prefs.wallpaperDimLevel * 255 / 100).coerceIn(0, 210)
        } else {
            42
        }
        wallpaperDimView.setBackgroundColor(Color.argb(dimAlpha, 0, 0, 0))

        // Thanh trạng thái trong suốt hoặc nền đậm
        val stripBg = if (prefs.dockTransparent) {
            if (palette.isLight) Color.argb(110, 245, 247, 251) else Color.argb(78, 8, 12, 22)
        } else {
            palette.dockBg
        }
        statusStrip.setBackgroundColor(stripBg)
        updateStatusBarText()

        val leftPad = visibleInsets.left + dp(8)
        val topPad = visibleInsets.top + dp(8)
        val rightPad = visibleInsets.right + dp(8)
        val bottomBarH = dp(26)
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

        val cardSurface = if (palette.isLight) {
            Color.argb(185, Color.red(palette.surface), Color.green(palette.surface), Color.blue(palette.surface))
        } else {
            Color.argb(128, Color.red(palette.surface), Color.green(palette.surface), Color.blue(palette.surface))
        }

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
                    setColor(cardSurface)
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
     * Bỏ qua chạm trong 6.0 giây màn hình chờ thương hiệu bắt buộc.
     */
    fun handleSurfaceClick(x: Float, y: Float) {
        if (!splashDismissed) return
        val ix = x.toInt()
        val iy = y.toInt()
        for (i in paneRectsInRoot.indices) {
            if (paneRectsInRoot[i].contains(ix, iy)) {
                onPaneTapped(i, prefs.getPanePackage(i))
                return
            }
        }
    }

    fun handleSurfaceScroll(distanceX: Float, distanceY: Float) {
        if (!splashDismissed || prefs.layoutLocked) return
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
        for (a in splashAnimators) a.cancel()
        splashAnimators.clear()
        handler.removeCallbacksAndMessages(null)
        super.dismiss()
    }
}
