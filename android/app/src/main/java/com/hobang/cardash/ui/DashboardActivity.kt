package com.hobang.cardash.ui

import android.Manifest
import android.app.AlertDialog
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.graphics.PorterDuff
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.BaseAdapter
import android.widget.FrameLayout
import android.widget.GridView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.hobang.cardash.R
import com.hobang.cardash.core.AppLauncher
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.DockPosition
import com.hobang.cardash.core.DrivingToolsHelper
import com.hobang.cardash.core.GpsSpeedTracker
import com.hobang.cardash.core.InstalledApp
import com.hobang.cardash.core.LayoutEngine
import com.hobang.cardash.core.LayoutMode
import com.hobang.cardash.core.MediaControllerHelper
import com.hobang.cardash.core.ThemePalette
import com.hobang.cardash.core.UiEffects
import com.hobang.cardash.core.UpdateChecker
import com.hobang.cardash.receiver.PowerConnectionReceiver
import com.hobang.cardash.service.FloatingDockService
import com.hobang.cardash.service.NowPlayingBus
import com.hobang.cardash.service.NowPlayingInfo
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

class DashboardActivity : AppCompatActivity(), PaneCardView.Listener {

    private lateinit var prefs: AppPrefs
    private lateinit var rootFrame: FrameLayout
    private lateinit var dockContainer: LinearLayout
    private lateinit var workspaceFrame: FrameLayout
    private lateinit var dividerHandle: View
    private lateinit var dividerGrip: View
    private lateinit var hudPillView: TextView
    private lateinit var nowPlayingPill: LinearLayout
    private lateinit var nowPlayingText: TextView

    // Cụm đồng hồ Taplo số + Pin/Nhiệt độ + Thời gian chạy xe
    private lateinit var clusterBox: LinearLayout
    private lateinit var clockText: TextView
    private lateinit var gpsValueText: TextView
    private lateinit var gpsUnitText: TextView
    private lateinit var batteryTempText: TextView
    private lateinit var tripTimerText: TextView

    // Nút Icon Vector đồng bộ trên Dock
    private lateinit var layoutIconBtn: ImageView
    private lateinit var micIconBtn: ImageView
    private lateinit var dndIconBtn: ImageView
    private lateinit var runAllIconBtn: ImageView
    private lateinit var swapIconBtn: ImageView
    private lateinit var mediaGroup: LinearLayout
    private lateinit var prevIconBtn: ImageView
    private lateinit var playPauseIconBtn: ImageView
    private lateinit var nextIconBtn: ImageView
    private lateinit var lockIconBtn: ImageView
    private lateinit var settingsIconBtn: ImageView
    private lateinit var ramBadge: TextView

    private val paneViews = ArrayList<PaneCardView>(4)
    private var dividerIsVertical = true
    private var currentSpeedKmh = 0
    private var batteryPercent = 100
    private var batteryTempC = 34.0f
    private var thermalWarned = false

    // Trip Timer & nhắc nghỉ ngơi sau 2 tiếng lái liên tục
    private var tripStartElapsedMs = 0L
    private var fatigueReminded = false

    // Cử chỉ lái xe không cần nhìn (2 ngón đổi bài / vuốt mép trái sáng / mép phải âm lượng)
    private var twoFingerStartX = 0f
    private var twoFingerTriggered = false
    private var edgeGestureMode = 0 // 0=none, 1=brightness(left), 2=volume(right)
    private var edgeStartY = 0f
    private var edgeStartVal = 0f

    private var expandedFromLayout: LayoutMode? = null
    private var expandedPaneOriginalIndex: Int = -1

    private var gpsTracker: GpsSpeedTracker? = null
    private var isDeepSleeping = false
    private var pendingAutoLaunch = false

    private val mainHandler = Handler(Looper.getMainLooper())
    private val clockFormat = SimpleDateFormat("HH:mm", Locale.getDefault())
    private val hideHudRunnable = Runnable { hudPillView.visibility = View.GONE }

    private val periodicTick = object : Runnable {
        override fun run() {
            clockText.text = clockFormat.format(Date())
            updateTripTimerDisplay()
            if (prefs.antiFreezeWatchdog) {
                checkMemoryWatchdog()
            }
            mainHandler.postDelayed(this, 20_000L)
        }
    }

    private val powerEventReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                PowerConnectionReceiver.ACTION_ENTER_DEEP_SLEEP -> enterDeepSleepMode()
                PowerConnectionReceiver.ACTION_EXIT_DEEP_SLEEP -> exitDeepSleepMode()
            }
        }
    }

    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent == null) return
            val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
            val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
            if (level >= 0 && scale > 0) {
                batteryPercent = ((level * 100f) / scale).roundToInt()
            }
            val tempTenths = intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 340)
            batteryTempC = tempTenths / 10f
            updateBatteryTempDisplay()
        }
    }

    private val density by lazy { resources.displayMetrics.density }
    private fun dp(v: Int): Int = (v * density).toInt()
    private fun scaledDp(v: Int): Int = (v * density * prefs.uiScaleSize.multiplier).roundToInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = AppPrefs(this)
        tripStartElapsedMs = SystemClock.elapsedRealtime()
        pendingAutoLaunch = intent?.getBooleanExtra(EXTRA_FROM_SPLASH, false) == true

        gpsTracker = GpsSpeedTracker(this) { kmh, _, _ ->
            currentSpeedKmh = kmh
            updateSpeedDisplay()
        }

        buildUi()
        setContentView(rootFrame)

        val powerFilter = IntentFilter().apply {
            addAction(PowerConnectionReceiver.ACTION_ENTER_DEEP_SLEEP)
            addAction(PowerConnectionReceiver.ACTION_EXIT_DEEP_SLEEP)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(powerEventReceiver, powerFilter, RECEIVER_NOT_EXPORTED)
            registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED), RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(powerEventReceiver, powerFilter)
            registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        }

        // Tự kiểm tra bản cập nhật mới âm thầm từ GitHub (1 lần/phiên, không ảnh hưởng khởi động)
        rootFrame.postDelayed({ UpdateChecker.checkSilently(this) }, 2500L)
    }

    override fun onResume() {
        super.onResume()
        exitDeepSleepMode()
        applyOrientationAndImmersive()
        applyScreenKeepOn()
        syncFloatingDock()
        syncGpsSpeed()
        applyCurrentTheme()
        applyInteractiveEffects()
        refreshPanesData()

        NowPlayingBus.listener = { info -> updateNowPlayingPill(info) }
        updateNowPlayingPill(NowPlayingBus.current)

        rootFrame.post {
            layoutDashboard(animatePanes = false)
            if (pendingAutoLaunch && prefs.autoLaunchAppsOnStart) {
                pendingAutoLaunch = false
                rootFrame.postDelayed({ launchAllVisiblePanes() }, 450L)
            }
        }

        mainHandler.removeCallbacks(periodicTick)
        mainHandler.post(periodicTick)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && prefs.immersiveFullscreen) {
            applyImmersiveMode()
        }
    }

    override fun onPause() {
        super.onPause()
        NowPlayingBus.listener = null
        mainHandler.removeCallbacks(periodicTick)
        gpsTracker?.stop()
    }

    override fun onDestroy() {
        super.onDestroy()
        NowPlayingBus.listener = null
        gpsTracker?.stop()
        try { unregisterReceiver(powerEventReceiver) } catch (_: Exception) {}
        try { unregisterReceiver(batteryReceiver) } catch (_: Exception) {}
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_RUNNING_LOW) {
            AppLauncher.clearIconCache()
            if (prefs.antiFreezeWatchdog && level >= TRIM_MEMORY_RUNNING_CRITICAL) {
                protectPrimaryNavigationPane()
            }
        }
    }

    // --- Cử chỉ lái xe không cần nhìn (Blind Driving Gestures) ---
    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (prefs.drivingGesturesEnabled && !isDeepSleeping) {
            if (handleDrivingGestures(ev)) {
                return true
            }
        }
        return super.dispatchTouchEvent(ev)
    }

    private fun handleDrivingGestures(ev: MotionEvent): Boolean {
        val wsLoc = IntArray(2)
        workspaceFrame.getLocationOnScreen(wsLoc)
        val wsW = workspaceFrame.width.toFloat().coerceAtLeast(1f)
        val wsH = workspaceFrame.height.toFloat().coerceAtLeast(1f)

        when (ev.actionMasked) {
            MotionEvent.ACTION_POINTER_DOWN -> {
                if (ev.pointerCount == 2) {
                    twoFingerStartX = (ev.getX(0) + ev.getX(1)) * 0.5f
                    twoFingerTriggered = false
                    edgeGestureMode = 0
                }
            }
            MotionEvent.ACTION_DOWN -> {
                val relX = ev.rawX - wsLoc[0]
                val edgeZone = wsW * 0.11f
                if (relX in 0f..edgeZone) {
                    edgeGestureMode = 1 // Mép trái -> Độ sáng
                    edgeStartY = ev.rawY
                    val cur = window.attributes.screenBrightness
                    edgeStartVal = if (cur < 0f) 0.7f else cur
                } else if (relX in (wsW - edgeZone)..wsW) {
                    edgeGestureMode = 2 // Mép phải -> Âm lượng
                    edgeStartY = ev.rawY
                    val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    val maxV = (am?.getStreamMaxVolume(AudioManager.STREAM_MUSIC) ?: 15).coerceAtLeast(1)
                    val curV = am?.getStreamVolume(AudioManager.STREAM_MUSIC) ?: 7
                    edgeStartVal = curV.toFloat() / maxV.toFloat()
                } else {
                    edgeGestureMode = 0
                }
            }
            MotionEvent.ACTION_MOVE -> {
                if (ev.pointerCount == 2 && !twoFingerTriggered) {
                    val curX = (ev.getX(0) + ev.getX(1)) * 0.5f
                    val dx = curX - twoFingerStartX
                    if (abs(dx) > dp(75)) {
                        twoFingerTriggered = true
                        UiEffects.hapticTap(workspaceFrame, prefs.hapticFeedbackEnabled)
                        if (dx > 0) {
                            MediaControllerHelper.previous(this)
                            showHudPill("⏮ Bài trước (Vuốt 2 ngón)")
                        } else {
                            MediaControllerHelper.next(this)
                            showHudPill("⏭ Bài tiếp theo (Vuốt 2 ngón)")
                        }
                        return true
                    }
                } else if (ev.pointerCount == 1 && edgeGestureMode != 0) {
                    val dy = edgeStartY - ev.rawY
                    if (abs(dy) > dp(18)) {
                        val delta = dy / (wsH * 0.65f)
                        val target = (edgeStartVal + delta).coerceIn(0.05f, 1.0f)
                        if (edgeGestureMode == 1) {
                            val lp = window.attributes
                            lp.screenBrightness = target
                            window.attributes = lp
                            showHudPill("Độ sáng: ${(target * 100f).roundToInt()}%")
                        } else if (edgeGestureMode == 2) {
                            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                            val maxV = (am?.getStreamMaxVolume(AudioManager.STREAM_MUSIC) ?: 15).coerceAtLeast(1)
                            val newVol = (target * maxV).roundToInt().coerceIn(0, maxV)
                            try {
                                am?.setStreamVolume(AudioManager.STREAM_MUSIC, newVol, 0)
                                showHudPill("Âm lượng: ${(newVol * 100 / maxV)}%")
                            } catch (_: SecurityException) {
                                showHudPill("Không thể đổi âm lượng khi đang bật Không làm phiền")
                            }
                        }
                        return true
                    }
                }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                val consumed = twoFingerTriggered
                twoFingerTriggered = false
                edgeGestureMode = 0
                if (consumed) return true
            }
        }
        return false
    }

    private fun showHudPill(text: String) {
        hudPillView.text = text
        hudPillView.visibility = View.VISIBLE
        hudPillView.bringToFront()
        mainHandler.removeCallbacks(hideHudRunnable)
        mainHandler.postDelayed(hideHudRunnable, 1400L)
    }

    private fun updateTripTimerDisplay() {
        val elapsedMin = ((SystemClock.elapsedRealtime() - tripStartElapsedMs) / 60_000L).toInt()
        val hrs = elapsedMin / 60
        val mins = elapsedMin % 60
        tripTimerText.text = String.format(Locale.getDefault(), "%02d:%02d", hrs, mins)
        if (elapsedMin >= 120 && !fatigueReminded) {
            fatigueReminded = true
            Toast.makeText(this, "Bạn đã lái liên tục 2 tiếng — hãy dừng nghỉ vài phút cho an toàn!", Toast.LENGTH_LONG).show()
        }
    }

    private fun updateNowPlayingPill(info: NowPlayingInfo?) {
        if (!prefs.showNowPlayingBar || info == null || info.title.isBlank()) {
            nowPlayingPill.visibility = View.GONE
            return
        }
        val artistPart = if (info.artist.isNotBlank()) " • ${info.artist}" else ""
        nowPlayingText.text = "♪ ${info.title}$artistPart"
        nowPlayingPill.visibility = View.VISIBLE
        nowPlayingPill.bringToFront()
    }

    private fun applyOrientationAndImmersive() {
        requestedOrientation = if (prefs.forceLandscape) {
            ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        } else {
            ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
        applyImmersiveMode()
    }

    private fun applyImmersiveMode() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        if (prefs.immersiveFullscreen) {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(WindowInsetsCompat.Type.systemBars())
        } else {
            controller.show(WindowInsetsCompat.Type.systemBars())
        }
    }

    private fun checkMemoryWatchdog() {
        val availMB = prefs.getAvailableRamMB()
        if (availMB in 1..180) {
            AppLauncher.clearIconCache()
            if (prefs.isLowRamActive) protectPrimaryNavigationPane()
        }
    }

    private fun protectPrimaryNavigationPane() {
        if (prefs.layoutMode.paneCount > 1) {
            prefs.layoutMode = LayoutMode.SINGLE_FULL
            layoutDashboard(animatePanes = true)
            Toast.makeText(this, "HoBang Watchdog: Đã giải phóng RAM, ưu tiên giữ Bản đồ", Toast.LENGTH_SHORT).show()
        }
    }

    private fun saveCurrentParkingPin(showToastMsg: Boolean) {
        val lat = gpsTracker?.lastLat
        val lon = gpsTracker?.lastLon
        if (lat != null && lon != null) {
            prefs.saveParkingLocation(lat, lon)
            if (showToastMsg) {
                Toast.makeText(this, "Đã lưu vị trí đỗ xe hiện tại!", Toast.LENGTH_SHORT).show()
            }
        } else if (showToastMsg) {
            Toast.makeText(this, "Chưa có tín hiệu GPS để lưu vị trí đỗ xe", Toast.LENGTH_SHORT).show()
        }
    }

    private fun enterDeepSleepMode() {
        if (isDeepSleeping) return
        isDeepSleeping = true
        // Tự động lưu vị trí đỗ xe ngay khi tắt máy xe!
        if (prefs.autoParkingPinEnabled) {
            saveCurrentParkingPin(showToastMsg = false)
        }
        gpsTracker?.stop()
        AppLauncher.clearIconCache()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val lp = window.attributes
        lp.screenBrightness = 0.01f
        window.attributes = lp
        Toast.makeText(this, "HoBang: Ngủ sâu & đã lưu vị trí đỗ xe", Toast.LENGTH_SHORT).show()
        moveTaskToBack(true)
    }

    private fun exitDeepSleepMode() {
        if (!isDeepSleeping) return
        isDeepSleeping = false
        tripStartElapsedMs = SystemClock.elapsedRealtime()
        fatigueReminded = false
        val lp = window.attributes
        lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        window.attributes = lp
        applyScreenKeepOn()
    }

    private fun applyScreenKeepOn() {
        if (prefs.keepScreenOn && !isDeepSleeping) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    private fun updateSpeedDisplay() {
        val palette = prefs.currentPalette()
        gpsValueText.text = currentSpeedKmh.toString()
        gpsValueText.setTextColor(
            if (currentSpeedKmh >= 80) Color.parseColor("#F59E0B") else palette.textPrimary
        )
    }

    private fun updateBatteryTempDisplay() {
        val palette = prefs.currentPalette()
        val tempInt = batteryTempC.roundToInt()
        batteryTempText.text = "${batteryPercent}% • ${tempInt}°"
        val overheating = (batteryTempC >= 43.0f)
        batteryTempText.setTextColor(if (overheating) Color.parseColor("#EF4444") else palette.textSecondary)

        if (overheating && prefs.thermalGuardEnabled && !thermalWarned && !isDeepSleeping) {
            thermalWarned = true
            val lp = window.attributes
            if (lp.screenBrightness < 0f || lp.screenBrightness > 0.55f) {
                lp.screenBrightness = 0.55f
                window.attributes = lp
            }
            Toast.makeText(this, "Cảnh báo máy nóng (${tempInt}°C): Đã tự hạ độ sáng bảo vệ máy", Toast.LENGTH_LONG).show()
        } else if (batteryTempC < 40.0f) {
            thermalWarned = false
        }
    }

    private fun syncGpsSpeed() {
        val show = prefs.showGpsSpeed
        gpsValueText.visibility = if (show) View.VISIBLE else View.GONE
        gpsUnitText.visibility = if (show) View.VISIBLE else View.GONE
        if (show || prefs.autoParkingPinEnabled) {
            val tracker = gpsTracker ?: return
            if (tracker.hasLocationPermission()) tracker.start() else gpsValueText.text = "--"
        } else {
            gpsTracker?.stop()
        }
    }

    private fun buildUi() {
        rootFrame = FrameLayout(this).apply {
            addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
                layoutDashboard(animatePanes = false)
            }
        }

        workspaceFrame = FrameLayout(this)

        for (i in 0 until 4) {
            val pane = PaneCardView(this, i).apply {
                listener = this@DashboardActivity
                visibility = View.GONE
            }
            paneViews.add(pane)
            workspaceFrame.addView(pane)
        }

        dividerHandle = FrameLayout(this).apply {
            visibility = View.GONE
            setOnTouchListener { _, event -> handleDividerTouch(event) }
        }
        dividerGrip = View(this).apply {
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#64748B"))
                cornerRadius = dp(3).toFloat()
            }
        }
        (dividerHandle as FrameLayout).addView(
            dividerGrip,
            FrameLayout.LayoutParams(dp(4), dp(46), Gravity.CENTER)
        )
        workspaceFrame.addView(dividerHandle)

        // HUD Pill nổi giữa màn hình (hiện % tỷ lệ chia, âm lượng, độ sáng, cử chỉ vuốt)
        hudPillView = TextView(this).apply {
            visibility = View.GONE
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#EB0F172A"))
                cornerRadius = dp(20).toFloat()
                setStroke(dp(1), Color.parseColor("#2563EB"))
            }
            setPadding(dp(16), dp(7), dp(16), dp(7))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER
            )
        }
        workspaceFrame.addView(hudPillView)

        // Thanh Now Playing Mini nổi gọn ở mép dưới (không tốn 1 ô chia màn hình riêng)
        nowPlayingPill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#E80F141F"))
                cornerRadius = dp(18).toFloat()
                setStroke(dp(1), Color.parseColor("#2A354D"))
            }
            setPadding(dp(12), dp(5), dp(10), dp(5))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            ).apply { bottomMargin = dp(10) }
            setOnClickListener {
                MediaControllerHelper.playPause(this@DashboardActivity)
                showHudPill("⏯ Phát / Tạm dừng nhạc")
            }
        }
        nowPlayingText = TextView(this).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            maxLines = 1
            maxEms = 22
            ellipsize = TextUtils.TruncateAt.END
        }
        nowPlayingPill.addView(nowPlayingText)
        workspaceFrame.addView(nowPlayingPill)

        // Thanh Dock phong cách Car Cockpit tối giản
        dockContainer = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            setPadding(dp(6), dp(6), dp(6), dp(6))
        }

        clusterBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(2), dp(2), dp(2), dp(2))
            setOnClickListener {
                if (gpsTracker?.hasLocationPermission() == false) {
                    ActivityCompat.requestPermissions(
                        this@DashboardActivity,
                        arrayOf(Manifest.permission.ACCESS_FINE_LOCATION),
                        REQ_LOCATION
                    )
                } else {
                    showParkingAndTripDialog()
                }
            }
        }

        clockText = TextView(this).apply {
            text = clockFormat.format(Date())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
        }

        gpsValueText = TextView(this).apply {
            text = "0"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            typeface = Typeface.create("sans-serif-light", Typeface.BOLD)
            gravity = Gravity.CENTER
            includeFontPadding = false
        }

        gpsUnitText = TextView(this).apply {
            text = "km/h"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 8.5f)
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.08f
            gravity = Gravity.CENTER
        }

        batteryTempText = TextView(this).apply {
            text = "100% • 34°"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 8.5f)
            gravity = Gravity.CENTER
        }

        tripTimerText = TextView(this).apply {
            text = "00:00"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 8.5f)
            gravity = Gravity.CENTER
        }

        clusterBox.addView(clockText)
        clusterBox.addView(gpsValueText)
        clusterBox.addView(gpsUnitText)
        clusterBox.addView(batteryTempText)
        clusterBox.addView(tripTimerText)

        layoutIconBtn = makeDockIconBtn(R.drawable.ic_hb_layout) {
            if (prefs.layoutLocked) Toast.makeText(this, "Đang khóa bố cục — bấm ổ khóa để mở", Toast.LENGTH_SHORT).show()
            else showLayoutMenuDialog()
        }

        micIconBtn = makeDockIconBtn(R.drawable.ic_hb_mic) { DrivingToolsHelper.launchVoiceAssistant(this) }
        runAllIconBtn = makeDockIconBtn(R.drawable.ic_hb_play) { launchAllVisiblePanes() }

        dndIconBtn = makeDockIconBtn(R.drawable.ic_hb_dnd) {
            DrivingToolsHelper.toggleDrivingDnd(this)
            applyCurrentTheme()
        }

        swapIconBtn = makeDockIconBtn(R.drawable.ic_hb_swap) {
            if (!prefs.layoutLocked) {
                prefs.swapPanes(0, 1)
                prefs.recordCurrentAsRecentSetup()
                refreshPanesData()
                animateVisiblePanes()
            }
        }

        mediaGroup = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(2), dp(2), dp(2), dp(2))
        }
        prevIconBtn = makeMiniMediaIcon(R.drawable.ic_hb_prev) { MediaControllerHelper.previous(this) }
        playPauseIconBtn = makeMiniMediaIcon(R.drawable.ic_hb_play) { MediaControllerHelper.playPause(this) }
        nextIconBtn = makeMiniMediaIcon(R.drawable.ic_hb_next) { MediaControllerHelper.next(this) }
        mediaGroup.addView(prevIconBtn)
        mediaGroup.addView(playPauseIconBtn)
        mediaGroup.addView(nextIconBtn)

        lockIconBtn = makeDockIconBtn(R.drawable.ic_hb_unlock) {
            prefs.layoutLocked = !prefs.layoutLocked
            refreshPanesData()
            applyCurrentTheme()
            layoutDashboard(animatePanes = false)
            showHudPill(if (prefs.layoutLocked) "🔒 Đã khóa bố cục" else "🔓 Đã mở khóa bố cục")
        }

        settingsIconBtn = makeDockIconBtn(R.drawable.ic_hb_settings) {
            startActivity(Intent(this, SettingsActivity::class.java))
        }

        ramBadge = TextView(this).apply {
            text = "LITE"
            setTextColor(Color.parseColor("#2ECC71"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 8.5f)
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.1f
            gravity = Gravity.CENTER
            visibility = View.GONE
        }

        dockContainer.addView(clusterBox)
        dockContainer.addView(layoutIconBtn)
        dockContainer.addView(micIconBtn)
        dockContainer.addView(runAllIconBtn)
        dockContainer.addView(dndIconBtn)
        dockContainer.addView(swapIconBtn)
        dockContainer.addView(mediaGroup)
        dockContainer.addView(lockIconBtn)
        dockContainer.addView(settingsIconBtn)
        dockContainer.addView(ramBadge)

        rootFrame.addView(workspaceFrame)
        rootFrame.addView(dockContainer)
    }

    private fun applyInteractiveEffects() {
        val anim = prefs.animationsEnabled
        val haptic = prefs.hapticFeedbackEnabled
        val list = listOf(
            layoutIconBtn, micIconBtn, runAllIconBtn,
            dndIconBtn, swapIconBtn, prevIconBtn, playPauseIconBtn, nextIconBtn,
            lockIconBtn, settingsIconBtn
        )
        for (v in list) UiEffects.attachSpringTouch(v, anim, haptic)
    }

    private fun animateVisiblePanes() {
        val anim = prefs.animationsEnabled
        for (pane in paneViews) {
            if (pane.visibility == View.VISIBLE) UiEffects.pulsePaneTransition(pane, anim)
        }
    }

    private fun makeDockIconBtn(resId: Int, onClick: () -> Unit): ImageView {
        return ImageView(this).apply {
            setImageResource(resId)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(dp(9), dp(9), dp(9), dp(9))
            setOnClickListener { onClick() }
        }
    }

    private fun makeMiniMediaIcon(resId: Int, onClick: () -> Unit): ImageView {
        return ImageView(this).apply {
            setImageResource(resId)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(dp(3), dp(5), dp(3), dp(5))
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f)
            setOnClickListener { onClick() }
        }
    }

    private fun makeRoundedPill(bg: Int, radiusDp: Int = 12): GradientDrawable {
        return GradientDrawable().apply {
            setColor(bg)
            cornerRadius = dp(radiusDp).toFloat()
        }
    }

    private fun applyCurrentTheme() {
        val palette = prefs.currentPalette()
        rootFrame.setBackgroundColor(palette.bg)
        workspaceFrame.setBackgroundColor(palette.bg)
        dockContainer.setBackgroundColor(palette.dockBg)

        clockText.setTextColor(palette.textSecondary)
        gpsUnitText.setTextColor(palette.textSecondary)
        tripTimerText.setTextColor(palette.textSecondary)
        updateSpeedDisplay()
        updateBatteryTempDisplay()

        layoutIconBtn.background = makeRoundedPill(palette.accent, 13)
        layoutIconBtn.setColorFilter(Color.WHITE, PorterDuff.Mode.SRC_IN)

        val secondaryBtns = listOf(micIconBtn, runAllIconBtn, swapIconBtn, settingsIconBtn)
        for (btn in secondaryBtns) {
            btn.background = makeRoundedPill(palette.pillBg, 13)
            btn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)
        }
        runAllIconBtn.setColorFilter(palette.accentGreen, PorterDuff.Mode.SRC_IN)
        micIconBtn.setColorFilter(palette.accent, PorterDuff.Mode.SRC_IN)

        val dndOn = DrivingToolsHelper.isDndActive(this)
        dndIconBtn.background = makeRoundedPill(if (dndOn) Color.parseColor("#6366F1") else palette.pillBg, 13)
        dndIconBtn.setColorFilter(if (dndOn) Color.WHITE else palette.textPrimary, PorterDuff.Mode.SRC_IN)

        lockIconBtn.setImageResource(if (prefs.layoutLocked) R.drawable.ic_hb_lock else R.drawable.ic_hb_unlock)
        lockIconBtn.background = makeRoundedPill(
            if (prefs.layoutLocked) Color.parseColor("#D97706") else palette.pillBg,
            13
        )
        lockIconBtn.setColorFilter(if (prefs.layoutLocked) Color.WHITE else palette.textPrimary, PorterDuff.Mode.SRC_IN)

        mediaGroup.background = makeRoundedPill(palette.pillBg, 13)
        prevIconBtn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)
        playPauseIconBtn.setColorFilter(palette.accent, PorterDuff.Mode.SRC_IN)
        nextIconBtn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)

        for (pane in paneViews) pane.applyPalette(palette)
    }

    private fun refreshPanesData() {
        val locked = prefs.layoutLocked
        for (i in 0 until 4) {
            paneViews[i].setLocked(locked)
            paneViews[i].setScalePercent(prefs.getPaneScalePercent(i))
            paneViews[i].bindPackage(prefs.getPanePackage(i))
        }
    }

    private fun activeLayoutMode(): LayoutMode {
        val current = prefs.layoutMode
        val maxPanes = prefs.effectiveMaxPanes
        return if (current.paneCount <= maxPanes) current
        else if (maxPanes <= 1) LayoutMode.SINGLE_FULL else LayoutMode.SPLIT_HORIZONTAL
    }

    private fun layoutDashboard(animatePanes: Boolean) {
        val totalW = rootFrame.width
        val totalH = rootFrame.height
        if (totalW < 50 || totalH < 50) return

        val dockThickness = scaledDp(74)
        val dockBottomH = scaledDp(62)
        val dockPos = prefs.dockPosition
        val isHorizontalDock = (dockPos == DockPosition.BOTTOM)
        dockContainer.orientation = if (isHorizontalDock) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL

        val dockLp = FrameLayout.LayoutParams(
            if (isHorizontalDock) totalW else dockThickness,
            if (isHorizontalDock) dockBottomH else totalH
        )
        val contentW = if (isHorizontalDock) totalW else (totalW - dockThickness)
        val contentH = if (isHorizontalDock) (totalH - dockBottomH) else totalH
        val contentLeft = if (dockPos == DockPosition.LEFT) dockThickness else 0

        when (dockPos) {
            DockPosition.LEFT -> dockLp.gravity = Gravity.START or Gravity.TOP
            DockPosition.RIGHT -> dockLp.gravity = Gravity.END or Gravity.TOP
            DockPosition.BOTTOM -> dockLp.gravity = Gravity.BOTTOM or Gravity.START
        }

        dockContainer.layoutParams = dockLp

        val wsLp = FrameLayout.LayoutParams(contentW, contentH.coerceAtLeast(50)).apply {
            leftMargin = contentLeft
            topMargin = 0
        }
        workspaceFrame.layoutParams = wsLp

        mediaGroup.visibility = if (prefs.showMediaControls) View.VISIBLE else View.GONE
        ramBadge.visibility = if (prefs.isLowRamActive) View.VISIBLE else View.GONE

        val gap = dp(3)
        for (i in 0 until dockContainer.childCount) {
            val child = dockContainer.getChildAt(i)
            if (child.visibility == View.GONE) continue
            val weight = if (child == clusterBox) 1.75f else 1f
            val lp = if (isHorizontalDock) {
                LinearLayout.LayoutParams(0, scaledDp(44), weight).apply {
                    marginStart = gap
                    marginEnd = gap
                }
            } else {
                LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, weight).apply {
                    topMargin = gap
                    bottomMargin = gap
                }
            }
            child.layoutParams = lp
        }

        val mode = activeLayoutMode()
        val pad = dp(8)
        val innerBounds = Rect(
            pad,
            pad,
            (wsLp.width - pad).coerceAtLeast(pad + 10),
            (wsLp.height - pad).coerceAtLeast(pad + 10)
        )
        val result = LayoutEngine.compute(
            mode = mode,
            bounds = innerBounds,
            primaryRatio = prefs.primarySplitRatio,
            secondaryRatio = prefs.secondarySplitRatio,
            gapPx = dp(8),
            dividerHitSlopPx = dp(12)
        )

        val showHeaders = prefs.showPaneHeaders
        for (i in 0 until 4) {
            val pane = paneViews[i]
            pane.setHeaderVisible(showHeaders)
            if (i < result.paneRects.size) {
                val r = result.paneRects[i]
                pane.visibility = View.VISIBLE
                pane.layoutParams = FrameLayout.LayoutParams(r.width(), r.height()).apply {
                    leftMargin = r.left
                    topMargin = r.top
                }
            } else {
                pane.visibility = View.GONE
            }
        }

        if (animatePanes) animateVisiblePanes()

        dividerIsVertical = result.primaryDividerVertical
        if (result.hasPrimaryDivider && !prefs.layoutLocked) {
            val dr = result.primaryDividerRect
            dividerHandle.visibility = View.VISIBLE
            dividerHandle.layoutParams = FrameLayout.LayoutParams(dr.width(), dr.height()).apply {
                leftMargin = dr.left
                topMargin = dr.top
            }
            dividerGrip.layoutParams = FrameLayout.LayoutParams(
                if (dividerIsVertical) dp(4) else dp(44),
                if (dividerIsVertical) dp(44) else dp(4),
                Gravity.CENTER
            )
            dividerHandle.bringToFront()
        } else {
            dividerHandle.visibility = View.GONE
        }
        nowPlayingPill.bringToFront()
        hudPillView.bringToFront()
    }

    private fun handleDividerTouch(event: MotionEvent): Boolean {
        if (prefs.layoutLocked) return false
        val wsW = workspaceFrame.width.toFloat().coerceAtLeast(1f)
        val wsH = workspaceFrame.height.toFloat().coerceAtLeast(1f)
        val wsLoc = IntArray(2)
        workspaceFrame.getLocationOnScreen(wsLoc)

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> {
                if (event.actionMasked == MotionEvent.ACTION_DOWN) {
                    UiEffects.hapticTap(dividerHandle, prefs.hapticFeedbackEnabled)
                    (dividerGrip.background as? GradientDrawable)?.setColor(Color.parseColor("#2563EB"))
                }
                val ratio = if (dividerIsVertical) {
                    (event.rawX - wsLoc[0]) / wsW
                } else {
                    (event.rawY - wsLoc[1]) / wsH
                }.coerceIn(0.22f, 0.78f)

                prefs.primarySplitRatio = ratio
                val pctA = (ratio * 100f).roundToInt()
                val pctB = 100 - pctA
                showHudPill(if (dividerIsVertical) "$pctA%  |  $pctB%" else "$pctA%  /  $pctB%")
                layoutDashboard(animatePanes = false)
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                (dividerGrip.background as? GradientDrawable)?.setColor(Color.parseColor("#64748B"))
                prefs.recordCurrentAsRecentSetup()
                return true
            }
        }
        return false
    }

    private fun showParkingAndTripDialog() {
        val saved = prefs.getParkingLocation()
        val parkLabel = if (saved != null) {
            val fmt = SimpleDateFormat("HH:mm dd/MM", Locale.getDefault())
            "Tìm xe đã đỗ (Lưu lúc ${fmt.format(Date(saved.third))})"
        } else {
            "Chưa có vị trí đỗ xe đã lưu"
        }

        val items = arrayOf(
            "Lưu vị trí đỗ xe hiện tại (GPS)",
            parkLabel,
            "Đặt lại đồng hồ chuyến đi (00:00)"
        )
        AlertDialog.Builder(this)
            .setTitle("Chuyến đi & Vị trí đỗ xe")
            .setItems(items) { _, which ->
                when (which) {
                    0 -> saveCurrentParkingPin(showToastMsg = true)
                    1 -> {
                        if (saved != null) DrivingToolsHelper.openParkingNavigation(this, saved.first, saved.second)
                        else Toast.makeText(this, "Hãy lưu vị trí đỗ xe hoặc bật tự lưu khi tắt máy xe", Toast.LENGTH_SHORT).show()
                    }
                    2 -> {
                        tripStartElapsedMs = SystemClock.elapsedRealtime()
                        fatigueReminded = false
                        updateTripTimerDisplay()
                        showHudPill("Đã đặt lại đồng hồ chuyến đi")
                    }
                }
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun showLayoutMenuDialog() {
        val palette = prefs.currentPalette()
        val maxPanes = prefs.effectiveMaxPanes
        val allowedModes = LayoutMode.values().filter { it.paneCount <= maxPanes }
        val recentSetups = prefs.getRecentSetups().filter { it.layoutMode.paneCount <= maxPanes }

        val scroll = android.widget.ScrollView(this).apply {
            setBackgroundColor(palette.surface)
        }
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(12), dp(16), dp(16))
        }

        lateinit var dialog: AlertDialog

        // 1. Phần Setup chia màn hình gần nhất
        if (recentSetups.isNotEmpty()) {
            container.addView(TextView(this).apply {
                text = "SETUP CHIA MÀN HÌNH GẦN NHẤT"
                setTextColor(palette.accent)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                typeface = Typeface.DEFAULT_BOLD
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { bottomMargin = dp(8) }
            })

            for (setup in recentSetups) {
                val ratioA = (setup.primaryRatio * 100f).roundToInt()
                val ratioStr = if (setup.layoutMode.paneCount > 1) " • $ratioA/${100 - ratioA}%" else ""
                val appNames = setup.panePackages.take(setup.layoutMode.paneCount)
                    .filter { it.isNotBlank() }
                    .joinToString(" + ") { AppLauncher.getAppLabel(this, it) }
                    .ifBlank { "Ô trống" }

                val card = LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    background = GradientDrawable().apply {
                        setColor(palette.surfaceAlt)
                        cornerRadius = dp(10).toFloat()
                        setStroke(dp(1), palette.border)
                    }
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { bottomMargin = dp(6) }
                    setOnClickListener {
                        prefs.applyRecentSetup(setup)
                        expandedFromLayout = null
                        refreshPanesData()
                        layoutDashboard(animatePanes = true)
                        showHudPill("Đã khôi phục setup gần nhất")
                        dialog.dismiss()
                    }
                }
                card.addView(TextView(this).apply {
                    text = "${setup.layoutMode.shortLabel}  ${setup.layoutMode.displayName}$ratioStr"
                    setTextColor(palette.textPrimary)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
                    typeface = Typeface.DEFAULT_BOLD
                })
                card.addView(TextView(this).apply {
                    text = appNames
                    setTextColor(palette.textSecondary)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                    maxLines = 1
                    ellipsize = TextUtils.TruncateAt.END
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { topMargin = dp(2) }
                })
                container.addView(card)
            }
        }

        // 2. Danh sách 6 kiểu chia màn hình gọn gàng
        container.addView(TextView(this).apply {
            text = if (prefs.isLowRamActive) "KIỂU CHIA MÀN HÌNH (LITE ≤ $maxPanes Ô)" else "CHỌN KIỂU CHIA MÀN HÌNH (6 KIỂU)"
            setTextColor(palette.textSecondary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = if (recentSetups.isNotEmpty()) dp(10) else 0
                bottomMargin = dp(8)
            }
        })

        for (mode in allowedModes) {
            val selected = (mode == prefs.layoutMode)
            val row = TextView(this).apply {
                text = "${mode.shortLabel}   ${mode.displayName}"
                setTextColor(if (selected) Color.WHITE else palette.textPrimary)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                typeface = Typeface.DEFAULT_BOLD
                background = GradientDrawable().apply {
                    setColor(if (selected) palette.accent else palette.surfaceAlt)
                    cornerRadius = dp(10).toFloat()
                    setStroke(dp(1), if (selected) palette.accent else palette.border)
                }
                setPadding(dp(14), dp(11), dp(14), dp(11))
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { bottomMargin = dp(6) }
                setOnClickListener {
                    prefs.layoutMode = mode
                    prefs.primarySplitRatio = mode.defaultPrimaryRatio
                    prefs.recordCurrentAsRecentSetup()
                    expandedFromLayout = null
                    layoutDashboard(animatePanes = true)
                    dialog.dismiss()
                }
            }
            container.addView(row)
        }

        scroll.addView(container)
        dialog = AlertDialog.Builder(this)
            .setTitle("Chia màn hình")
            .setView(scroll)
            .setNegativeButton("Đóng", null)
            .create()
        dialog.show()
    }

    private fun launchAllVisiblePanes() {
        val count = activeLayoutMode().paneCount
        var launchedAny = false
        for (i in 0 until count) {
            val pkg = prefs.getPanePackage(i) ?: continue
            val rect = paneViews[i].computeScreenRect()
            rootFrame.postDelayed({
                AppLauncher.launchAppInBounds(
                    context = this,
                    packageName = pkg,
                    screenBounds = rect,
                    preferAdjacent = (i > 0),
                    useFreeformBounds = prefs.useFreeformBounds
                )
            }, i * 260L)
            launchedAny = true
        }
        if (!launchedAny) {
            Toast.makeText(this, "Hãy chạm '+' trên các ô để thêm ứng dụng trước", Toast.LENGTH_SHORT).show()
        }
    }

    private fun syncFloatingDock() {
        val serviceIntent = Intent(this, FloatingDockService::class.java)
        if (prefs.floatingDockEnabled &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(this))
        ) startService(serviceIntent) else stopService(serviceIntent)
    }

    // --- PaneCardView.Listener ---

    override fun onPickAppRequested(paneIndex: Int) {
        val apps = AppLauncher.loadInstalledApps(this, onlyAllowed = true, prefs = prefs)
        if (apps.isEmpty()) {
            startActivity(Intent(this, AppSelectorActivity::class.java))
            return
        }
        val palette = prefs.currentPalette()
        val grid = GridView(this).apply {
            numColumns = if (resources.displayMetrics.widthPixels > resources.displayMetrics.heightPixels) 4 else 3
            verticalSpacing = dp(10)
            horizontalSpacing = dp(10)
            setPadding(dp(14), dp(14), dp(14), dp(14))
            setBackgroundColor(palette.surface)
        }
        val dialog = AlertDialog.Builder(this)
            .setTitle("Chọn ứng dụng cho Ô ${paneIndex + 1}")
            .setView(grid)
            .setNeutralButton("Thêm app khác") { _, _ -> startActivity(Intent(this, AppSelectorActivity::class.java)) }
            .setNegativeButton("Đóng", null)
            .create()
        grid.adapter = QuickAppGridAdapter(apps, palette)
        grid.setOnItemClickListener { _, _, position, _ ->
            val picked = apps[position]
            prefs.setPanePackage(paneIndex, picked.packageName)
            prefs.recordCurrentAsRecentSetup()
            paneViews[paneIndex].bindPackage(picked.packageName)
            dialog.dismiss()
        }
        dialog.show()
    }

    override fun onLaunchAppRequested(paneIndex: Int, packageName: String, screenBounds: Rect) {
        UiEffects.hapticTap(paneViews[paneIndex], prefs.hapticFeedbackEnabled)
        AppLauncher.launchAppInBounds(this, packageName, screenBounds, paneIndex > 0, prefs.useFreeformBounds)
    }

    override fun onClearAppRequested(paneIndex: Int) {
        prefs.setPanePackage(paneIndex, null)
        paneViews[paneIndex].bindPackage(null)
    }

    override fun onCycleScaleRequested(paneIndex: Int) {
        val nextScale = prefs.cyclePaneScalePercent(paneIndex)
        paneViews[paneIndex].setScalePercent(nextScale)
        showHudPill("Ô ${paneIndex + 1}: Tỉ lệ $nextScale%")
    }

    override fun onToggleFullscreenRequested(paneIndex: Int) {
        UiEffects.hapticTap(paneViews[paneIndex], prefs.hapticFeedbackEnabled)
        if (prefs.layoutMode == LayoutMode.SINGLE_FULL && expandedFromLayout != null) {
            if (expandedPaneOriginalIndex > 0) prefs.swapPanes(0, expandedPaneOriginalIndex)
            prefs.layoutMode = expandedFromLayout!!
            expandedFromLayout = null
            expandedPaneOriginalIndex = -1
        } else {
            expandedFromLayout = prefs.layoutMode
            expandedPaneOriginalIndex = paneIndex
            if (paneIndex > 0) prefs.swapPanes(0, paneIndex)
            prefs.layoutMode = LayoutMode.SINGLE_FULL
        }
        refreshPanesData()
        layoutDashboard(animatePanes = true)
    }

    private inner class QuickAppGridAdapter(
        private val items: List<InstalledApp>,
        private val palette: ThemePalette
    ) : BaseAdapter() {
        override fun getCount(): Int = items.size
        override fun getItem(position: Int): InstalledApp = items[position]
        override fun getItemId(position: Int): Long = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup?): View {
            val container = (convertView as? LinearLayout) ?: LinearLayout(this@DashboardActivity).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                setPadding(dp(6), dp(8), dp(6), dp(8))
                background = GradientDrawable().apply {
                    setColor(palette.surfaceAlt)
                    cornerRadius = dp(12).toFloat()
                }
                addView(ImageView(this@DashboardActivity).apply {
                    id = 1001
                    layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
                })
                addView(TextView(this@DashboardActivity).apply {
                    id = 1002
                    setTextColor(palette.textPrimary)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                    gravity = Gravity.CENTER
                    maxLines = 1
                    ellipsize = TextUtils.TruncateAt.END
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { topMargin = dp(4) }
                })
            }
            val app = items[position]
            container.findViewById<ImageView>(1001).setImageDrawable(AppLauncher.getAppIcon(this@DashboardActivity, app.packageName))
            container.findViewById<TextView>(1002).text = app.label
            return container
        }
    }

    companion object {
        private const val REQ_LOCATION = 401
        const val EXTRA_FROM_SPLASH = "extra_from_splash"
    }
}
