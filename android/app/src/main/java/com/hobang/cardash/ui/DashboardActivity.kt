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
import android.view.animation.DecelerateInterpolator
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
    private lateinit var wallpaperImageView: ImageView
    private lateinit var wallpaperDimView: View
    private lateinit var dockContainer: LinearLayout
    private lateinit var workspaceFrame: FrameLayout
    private lateinit var dividerHandle: View
    private lateinit var dividerGrip: View
    private lateinit var dividerPreviewGuide: View
    private lateinit var hudPillView: TextView
    private lateinit var nowPlayingPill: LinearLayout
    private lateinit var nowPlayingText: TextView

    // Ngăn kéo Tất cả ứng dụng (Vuốt từ phải sang trái để mở)
    private lateinit var allAppsBackdrop: View
    private lateinit var allAppsDrawer: LinearLayout
    private lateinit var drawerTitleText: TextView
    private lateinit var drawerCloseBtn: ImageView
    private lateinit var drawerPaneTabs: LinearLayout
    private lateinit var drawerGridView: GridView
    private var isDrawerOpen = false
    private var drawerTargetPaneIndex = 0

    // Cụm đồng hồ Taplo số + Pin/Nhiệt độ (Top Dock)
    private lateinit var clusterBox: LinearLayout
    private lateinit var clockText: TextView
    private lateinit var gpsValueText: TextView
    private lateinit var gpsUnitText: TextView
    private lateinit var batteryTempText: TextView
    private lateinit var tripTimerText: TextView

    // 3 ứng dụng bật gần nhất ở giữa Dock
    private lateinit var recentAppsContainer: LinearLayout
    private val recentAppBtns = ArrayList<ImageView>(3)
    private val recentAppSlots = arrayOfNulls<String>(3)

    // Các nút điều khiển ở dưới Dock (Chia màn, Mic, Khóa, Cài đặt, Phím Home)
    private lateinit var bottomDockGroup: LinearLayout
    private lateinit var layoutIconBtn: ImageView
    private lateinit var micIconBtn: ImageView
    private lateinit var lockIconBtn: ImageView
    private lateinit var settingsIconBtn: ImageView
    private lateinit var homeIconBtn: ImageView
    private lateinit var ramBadge: TextView

    private val paneViews = ArrayList<PaneCardView>(4)
    private var dividerIsVertical = true
    private var dividerDragging = false
    private var pendingDividerRatio = 0.50f
    private var currentSpeedKmh = 0
    private var batteryPercent = 100
    private var batteryTempC = 34.0f
    private var thermalWarned = false

    // Trip Timer & nhắc nghỉ ngơi sau 2 tiếng lái liên tục
    private var tripStartElapsedMs = 0L
    private var fatigueReminded = false

    // Cử chỉ vuốt phải -> trái mở Tất cả ứng dụng & cử chỉ lái xe
    private var swipeStartX = 0f
    private var swipeStartY = 0f
    private var swipeHandled = false
    private var twoFingerStartX = 0f
    private var twoFingerTriggered = false
    private var edgeGestureMode = 0 // 0=none, 1=brightness(left), 2=volume(right)
    private var edgeStartX = 0f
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

        // Tự kiểm tra bản cập nhật mới âm thầm từ GitHub
        rootFrame.postDelayed({ UpdateChecker.checkSilently(this) }, 2500L)
    }

    override fun onResume() {
        super.onResume()
        exitDeepSleepMode()
        applyOrientationAndImmersive()
        applyScreenKeepOn()
        syncFloatingDock()
        syncGpsSpeed()
        applyWallpaper()
        applyCurrentTheme()
        applyInteractiveEffects()
        refreshPanesData()
        refreshRecentAppsDock()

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
            AppPrefs.clearWallpaperCache()
            if (prefs.antiFreezeWatchdog && level >= TRIM_MEMORY_RUNNING_CRITICAL) {
                protectPrimaryNavigationPane()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (isDrawerOpen) {
            closeAllAppsDrawer()
            return
        }
        super.onBackPressed()
    }

    // --- Xử lý vuốt Phải -> Trái mở Tất cả ứng dụng & Cử chỉ lái xe ---
    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (!isDeepSleeping && !dividerDragging) {
            if (handleDrawerSwipeGesture(ev)) {
                return true
            }
            if (!isDrawerOpen && prefs.drivingGesturesEnabled) {
                if (handleDrivingGestures(ev)) {
                    return true
                }
            }
        }
        return super.dispatchTouchEvent(ev)
    }

    private fun handleDrawerSwipeGesture(ev: MotionEvent): Boolean {
        if (!prefs.swipeLeftAllAppsEnabled && !isDrawerOpen) return false
        when (ev.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                swipeStartX = ev.rawX
                swipeStartY = ev.rawY
                swipeHandled = false
            }
            MotionEvent.ACTION_MOVE -> {
                if (ev.pointerCount == 1 && !swipeHandled) {
                    val dx = ev.rawX - swipeStartX
                    val dy = ev.rawY - swipeStartY
                    if (!isDrawerOpen) {
                        // Vuốt từ phải sang trái để mở ngăn kéo Tất cả ứng dụng
                        if (dx < -dp(58) && abs(dx) > abs(dy) * 1.45f) {
                            swipeHandled = true
                            edgeGestureMode = 0
                            openAllAppsDrawer()
                            return true
                        }
                    } else {
                        // Đang mở ngăn kéo: vuốt từ trái sang phải để đóng
                        if (dx > dp(52) && abs(dx) > abs(dy) * 1.45f) {
                            swipeHandled = true
                            closeAllAppsDrawer()
                            return true
                        }
                    }
                }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                val consumed = swipeHandled
                swipeHandled = false
                if (consumed) return true
            }
        }
        return false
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
                val edgeZone = wsW * 0.10f
                edgeStartX = ev.rawX
                edgeStartY = ev.rawY
                if (relX in 0f..edgeZone) {
                    edgeGestureMode = 1 // Mép trái -> Độ sáng
                    val cur = window.attributes.screenBrightness
                    edgeStartVal = if (cur < 0f) 0.7f else cur
                } else if (relX in (wsW - edgeZone)..wsW) {
                    edgeGestureMode = 2 // Mép phải -> Âm lượng (chỉ khi vuốt dọc)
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
                    val dx = abs(ev.rawX - edgeStartX)
                    val dy = edgeStartY - ev.rawY
                    if (abs(dy) > dp(22) && abs(dy) > dx * 1.35f) {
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
            AppPrefs.clearWallpaperCache()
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
        if (prefs.autoParkingPinEnabled) {
            saveCurrentParkingPin(showToastMsg = false)
        }
        gpsTracker?.stop()
        AppLauncher.clearIconCache()
        AppPrefs.clearWallpaperCache()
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
        batteryTempText.text = "${batteryPercent}%"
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

    private fun applyWallpaper() {
        val dm = resources.displayMetrics
        val bmp = prefs.loadWallpaperBitmap(dm.widthPixels, dm.heightPixels)
        wallpaperImageView.setImageBitmap(bmp)
        val dimAlpha = if (prefs.hasActiveCustomWallpaper()) {
            (prefs.wallpaperDimLevel * 255 / 100).coerceIn(0, 210)
        } else {
            42
        }
        wallpaperDimView.setBackgroundColor(Color.argb(dimAlpha, 0, 0, 0))
    }

    private fun buildUi() {
        rootFrame = FrameLayout(this).apply {
            addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
                layoutDashboard(animatePanes = false)
            }
        }

        // Lớp ảnh nền mặc định tím-indigo / ảnh cá nhân thư viện ảnh
        wallpaperImageView = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }
        wallpaperDimView = View(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }
        rootFrame.addView(wallpaperImageView)
        rootFrame.addView(wallpaperDimView)

        workspaceFrame = FrameLayout(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
        }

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
                setColor(Color.parseColor("#94A3B8"))
                cornerRadius = dp(3).toFloat()
            }
        }
        (dividerHandle as FrameLayout).addView(
            dividerGrip,
            FrameLayout.LayoutParams(dp(4), dp(42), Gravity.CENTER)
        )
        workspaceFrame.addView(dividerHandle)

        // Thanh dẫn hướng vàng kim 60 FPS khi kéo chia màn hình (2-Phase Lightweight Drag)
        dividerPreviewGuide = View(this).apply {
            visibility = View.GONE
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#E5D4AF37"))
                cornerRadius = dp(3).toFloat()
            }
        }
        workspaceFrame.addView(dividerPreviewGuide)

        // HUD Pill nổi giữa màn hình
        hudPillView = TextView(this).apply {
            visibility = View.GONE
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#EB0F172A"))
                cornerRadius = dp(18).toFloat()
                setStroke(dp(1), Color.parseColor("#D4AF37"))
            }
            setPadding(dp(14), dp(6), dp(14), dp(6))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER
            )
        }
        workspaceFrame.addView(hudPillView)

        // Thanh Now Playing Mini nổi gọn ở mép dưới
        nowPlayingPill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#D80F141F"))
                cornerRadius = dp(16).toFloat()
                setStroke(dp(1), Color.parseColor("#38D4AF37"))
            }
            setPadding(dp(12), dp(4), dp(10), dp(4))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            ).apply { bottomMargin = dp(8) }
            setOnClickListener {
                MediaControllerHelper.playPause(this@DashboardActivity)
                showHudPill("⏯ Phát / Tạm dừng nhạc")
            }
        }
        nowPlayingText = TextView(this).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            maxLines = 1
            maxEms = 22
            ellipsize = TextUtils.TruncateAt.END
        }
        nowPlayingPill.addView(nowPlayingText)
        workspaceFrame.addView(nowPlayingPill)

        // --- Thanh Dock siêu gọn 3/5 (đồng bộ hoàn toàn với HoBang iOS v1.6.26) ---
        dockContainer = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            setPadding(dp(3), dp(5), dp(3), dp(5))
        }

        // 1. Cụm trên: Đồng hồ + Tốc độ GPS + Pin
        clusterBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(1), dp(2), dp(1), dp(2))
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
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 1
        }

        gpsValueText = TextView(this).apply {
            text = "0"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.create("sans-serif-light", Typeface.BOLD)
            gravity = Gravity.CENTER
            includeFontPadding = false
        }

        gpsUnitText = TextView(this).apply {
            text = "km/h"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 7f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }

        batteryTempText = TextView(this).apply {
            text = "100%"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 7.5f)
            gravity = Gravity.CENTER
            maxLines = 1
        }

        tripTimerText = TextView(this).apply {
            text = "00:00"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 7f)
            gravity = Gravity.CENTER
            visibility = View.GONE
        }

        clusterBox.addView(clockText)
        clusterBox.addView(gpsValueText)
        clusterBox.addView(gpsUnitText)
        clusterBox.addView(batteryTempText)
        clusterBox.addView(tripTimerText)

        // 2. Phần giữa Dock: 3 ứng dụng bật gần nhất
        recentAppsContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(1), dp(2), dp(1), dp(2))
        }
        for (i in 0 until 3) {
            val slotIdx = i
            val btn = ImageView(this).apply {
                scaleType = ImageView.ScaleType.FIT_CENTER
                setPadding(dp(3), dp(3), dp(3), dp(3))
                setOnClickListener { onRecentDockAppClicked(slotIdx) }
            }
            recentAppBtns.add(btn)
            recentAppsContainer.addView(btn)
        }

        // 3. Cụm dưới Dock: Chia màn hình, Mic, Khóa, Cài đặt, Phím Home
        bottomDockGroup = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }

        layoutIconBtn = makeDockIconBtn(R.drawable.ic_hb_layout) {
            if (prefs.layoutLocked) Toast.makeText(this, "Đang khóa bố cục — bấm ổ khóa để mở", Toast.LENGTH_SHORT).show()
            else showLayoutMenuDialog()
        }

        micIconBtn = makeDockIconBtn(R.drawable.ic_hb_mic) { DrivingToolsHelper.launchVoiceAssistant(this) }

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

        homeIconBtn = makeDockIconBtn(R.drawable.ic_hb_home) {
            goToSystemHome()
        }

        ramBadge = TextView(this).apply {
            text = "LITE"
            setTextColor(Color.parseColor("#2ECC71"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 7f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            visibility = View.GONE
        }

        bottomDockGroup.addView(layoutIconBtn)
        bottomDockGroup.addView(micIconBtn)
        bottomDockGroup.addView(lockIconBtn)
        bottomDockGroup.addView(settingsIconBtn)
        bottomDockGroup.addView(homeIconBtn)
        bottomDockGroup.addView(ramBadge)

        dockContainer.addView(clusterBox)
        dockContainer.addView(recentAppsContainer)
        dockContainer.addView(bottomDockGroup)

        // --- Ngăn kéo Tất cả ứng dụng (Vuốt Phải -> Trái) ---
        allAppsBackdrop = View(this).apply {
            setBackgroundColor(Color.parseColor("#9904070E"))
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            setOnClickListener { closeAllAppsDrawer() }
        }

        allAppsDrawer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(dp(14), dp(12), dp(14), dp(12))
            isClickable = true
        }

        val drawerHeader = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(8) }
        }
        drawerTitleText = TextView(this).apply {
            text = "Tất cả ứng dụng"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        drawerCloseBtn = ImageView(this).apply {
            setImageResource(R.drawable.ic_hb_close)
            setColorFilter(Color.WHITE, PorterDuff.Mode.SRC_IN)
            setPadding(dp(6), dp(6), dp(6), dp(6))
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#33FFFFFF"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(28), dp(28))
            setOnClickListener { closeAllAppsDrawer() }
        }
        drawerHeader.addView(drawerTitleText)
        drawerHeader.addView(drawerCloseBtn)

        drawerPaneTabs = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(10) }
        }

        drawerGridView = GridView(this).apply {
            numColumns = 4
            verticalSpacing = dp(8)
            horizontalSpacing = dp(8)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        }

        allAppsDrawer.addView(drawerHeader)
        allAppsDrawer.addView(drawerPaneTabs)
        allAppsDrawer.addView(drawerGridView)

        rootFrame.addView(workspaceFrame)
        rootFrame.addView(dockContainer)
        rootFrame.addView(allAppsBackdrop)
        rootFrame.addView(allAppsDrawer)
    }

    private fun goToSystemHome() {
        UiEffects.hapticTap(homeIconBtn, prefs.hapticFeedbackEnabled)
        try {
            val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_HOME)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(homeIntent)
        } catch (_: Exception) {
            moveTaskToBack(true)
        }
    }

    private fun openAllAppsDrawer() {
        if (isDrawerOpen) return
        isDrawerOpen = true
        UiEffects.hapticTap(rootFrame, prefs.hapticFeedbackEnabled)

        val totalW = rootFrame.width.coerceAtLeast(resources.displayMetrics.widthPixels)
        val drawerW = minOf((totalW * 0.66f).toInt(), dp(440)).coerceAtLeast(dp(260))
        allAppsDrawer.layoutParams = FrameLayout.LayoutParams(
            drawerW,
            FrameLayout.LayoutParams.MATCH_PARENT,
            Gravity.END
        )

        val palette = prefs.currentPalette()
        allAppsDrawer.background = GradientDrawable().apply {
            setColor(if (palette.isLight) Color.parseColor("#F2F5F7FB") else Color.parseColor("#F00C101B"))
            setStroke(dp(1), Color.parseColor("#44D4AF37"))
        }
        drawerTitleText.setTextColor(palette.textPrimary)
        drawerCloseBtn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)

        val activeCount = activeLayoutMode().paneCount
        if (drawerTargetPaneIndex >= activeCount) drawerTargetPaneIndex = 0
        rebuildDrawerPaneTabs(activeCount, palette)

        val apps = AppLauncher.loadInstalledApps(this, onlyAllowed = true, prefs = prefs)
        drawerTitleText.text = "Tất cả ứng dụng (${apps.size})"
        drawerGridView.numColumns = if (drawerW >= dp(360)) 4 else 3
        drawerGridView.adapter = QuickAppGridAdapter(apps, palette)
        drawerGridView.setOnItemClickListener { _, _, position, _ ->
            val picked = apps[position]
            val targetPane = drawerTargetPaneIndex.coerceIn(0, activeLayoutMode().paneCount - 1)
            prefs.setPanePackage(targetPane, picked.packageName)
            prefs.recordRecentApp(picked.packageName)
            prefs.recordCurrentAsRecentSetup()
            paneViews[targetPane].bindPackage(picked.packageName)
            refreshRecentAppsDock()
            closeAllAppsDrawer()
            val rect = paneViews[targetPane].computeScreenRect()
            AppLauncher.launchAppInBounds(this, picked.packageName, rect, targetPane > 0, prefs.useFreeformBounds)
        }

        allAppsBackdrop.visibility = View.VISIBLE
        allAppsDrawer.visibility = View.VISIBLE
        allAppsBackdrop.bringToFront()
        allAppsDrawer.bringToFront()

        if (prefs.animationsEnabled) {
            allAppsBackdrop.alpha = 0f
            allAppsBackdrop.animate().alpha(1f).setDuration(200L).start()
            allAppsDrawer.translationX = drawerW.toFloat()
            allAppsDrawer.animate()
                .translationX(0f)
                .setDuration(240L)
                .setInterpolator(DecelerateInterpolator())
                .start()
        } else {
            allAppsBackdrop.alpha = 1f
            allAppsDrawer.translationX = 0f
        }
    }

    private fun rebuildDrawerPaneTabs(activeCount: Int, palette: ThemePalette) {
        drawerPaneTabs.removeAllViews()
        for (i in 0 until activeCount) {
            val idx = i
            val selected = (idx == drawerTargetPaneIndex)
            val tab = TextView(this).apply {
                text = "Ô ${idx + 1}"
                setTextColor(if (selected) Color.WHITE else palette.textSecondary)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                background = GradientDrawable().apply {
                    setColor(if (selected) palette.accent else palette.pillBg)
                    cornerRadius = dp(8).toFloat()
                }
                setPadding(dp(10), dp(6), dp(10), dp(6))
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (idx > 0) marginStart = dp(6)
                }
                setOnClickListener {
                    drawerTargetPaneIndex = idx
                    rebuildDrawerPaneTabs(activeCount, palette)
                }
            }
            drawerPaneTabs.addView(tab)
        }
    }

    private fun closeAllAppsDrawer() {
        if (!isDrawerOpen) return
        isDrawerOpen = false
        if (prefs.animationsEnabled) {
            val drawerW = allAppsDrawer.width.coerceAtLeast(dp(260)).toFloat()
            allAppsBackdrop.animate().alpha(0f).setDuration(180L).withEndAction {
                allAppsBackdrop.visibility = View.GONE
            }.start()
            allAppsDrawer.animate()
                .translationX(drawerW)
                .setDuration(200L)
                .setInterpolator(DecelerateInterpolator())
                .withEndAction {
                    allAppsDrawer.visibility = View.GONE
                    allAppsDrawer.translationX = 0f
                }
                .start()
        } else {
            allAppsBackdrop.visibility = View.GONE
            allAppsDrawer.visibility = View.GONE
        }
    }

    private fun refreshRecentAppsDock() {
        val recents = prefs.getRecentAppPackages().toMutableList()
        // Nếu chưa đủ 3 app gần nhất thì bổ sung từ các ô đang gán để thanh Dock luôn sinh động
        for (i in 0 until 4) {
            if (recents.size >= 3) break
            val pkg = prefs.getPanePackage(i)
            if (!pkg.isNullOrBlank() && !recents.contains(pkg)) recents.add(pkg)
        }
        val palette = prefs.currentPalette()
        val transparent = prefs.dockTransparent
        val slotBg = if (transparent) {
            if (palette.isLight) Color.argb(95, 255, 255, 255) else Color.argb(66, 255, 255, 255)
        } else {
            palette.pillBg
        }

        for (i in 0 until 3) {
            val pkg = recents.getOrNull(i)
            recentAppSlots[i] = pkg
            val btn = recentAppBtns[i]
            btn.background = makeRoundedPill(slotBg, 8)
            if (!pkg.isNullOrBlank()) {
                val icon = AppLauncher.getAppIcon(this, pkg)
                btn.clearColorFilter()
                if (icon != null) {
                    btn.setImageDrawable(icon)
                    btn.alpha = 1.0f
                } else {
                    btn.setImageResource(R.drawable.ic_hb_apps)
                    btn.setColorFilter(palette.textSecondary, PorterDuff.Mode.SRC_IN)
                    btn.alpha = 0.65f
                }
            } else {
                btn.setImageResource(R.drawable.ic_hb_plus)
                btn.setColorFilter(palette.textSecondary, PorterDuff.Mode.SRC_IN)
                btn.alpha = 0.45f
            }
        }
    }

    private fun onRecentDockAppClicked(slotIndex: Int) {
        val pkg = recentAppSlots.getOrNull(slotIndex)
        if (pkg.isNullOrBlank()) {
            openAllAppsDrawer()
            return
        }
        UiEffects.hapticTap(recentAppBtns[slotIndex], prefs.hapticFeedbackEnabled)
        prefs.recordRecentApp(pkg)
        // Tìm xem app đã có trong ô nào chưa; nếu chưa thì mở vào Ô 1
        var targetPane = 0
        val paneCount = activeLayoutMode().paneCount
        for (i in 0 until paneCount) {
            if (prefs.getPanePackage(i) == pkg) {
                targetPane = i
                break
            }
        }
        prefs.setPanePackage(targetPane, pkg)
        paneViews[targetPane].bindPackage(pkg)
        refreshRecentAppsDock()
        val rect = paneViews[targetPane].computeScreenRect()
        AppLauncher.launchAppInBounds(this, pkg, rect, targetPane > 0, prefs.useFreeformBounds)
    }

    private fun applyInteractiveEffects() {
        val anim = prefs.animationsEnabled
        val haptic = prefs.hapticFeedbackEnabled
        val list = ArrayList<View>().apply {
            add(layoutIconBtn)
            add(micIconBtn)
            add(lockIconBtn)
            add(settingsIconBtn)
            add(homeIconBtn)
            addAll(recentAppBtns)
        }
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
            setPadding(dp(5), dp(5), dp(5), dp(5))
            setOnClickListener { onClick() }
        }
    }

    private fun makeRoundedPill(bg: Int, radiusDp: Int = 9): GradientDrawable {
        return GradientDrawable().apply {
            setColor(bg)
            cornerRadius = dp(radiusDp).toFloat()
        }
    }

    private fun applyCurrentTheme() {
        val palette = prefs.currentPalette()
        val transparent = prefs.dockTransparent
        rootFrame.setBackgroundColor(palette.bg)
        workspaceFrame.setBackgroundColor(Color.TRANSPARENT)

        // Thanh Dock trong suốt hoặc nền đậm theo cài đặt
        val dockBgColor = if (transparent) {
            if (palette.isLight) Color.argb(108, 240, 244, 250) else Color.argb(72, 8, 12, 22)
        } else {
            palette.dockBg
        }
        dockContainer.background = GradientDrawable().apply {
            setColor(dockBgColor)
            setStroke(
                dp(1),
                if (transparent) Color.argb(50, 255, 255, 255) else palette.border
            )
        }

        clockText.setTextColor(palette.textPrimary)
        gpsUnitText.setTextColor(palette.textSecondary)
        tripTimerText.setTextColor(palette.textSecondary)
        updateSpeedDisplay()
        updateBatteryTempDisplay()

        val pillNeutral = if (transparent) {
            if (palette.isLight) Color.argb(120, 255, 255, 255) else Color.argb(68, 255, 255, 255)
        } else {
            palette.pillBg
        }

        layoutIconBtn.background = makeRoundedPill(
            if (transparent) Color.argb(196, Color.red(palette.accent), Color.green(palette.accent), Color.blue(palette.accent))
            else palette.accent,
            9
        )
        layoutIconBtn.setColorFilter(Color.WHITE, PorterDuff.Mode.SRC_IN)

        micIconBtn.background = makeRoundedPill(pillNeutral, 9)
        micIconBtn.setColorFilter(if (transparent && !palette.isLight) Color.parseColor("#60A5FA") else palette.accent, PorterDuff.Mode.SRC_IN)

        lockIconBtn.setImageResource(if (prefs.layoutLocked) R.drawable.ic_hb_lock else R.drawable.ic_hb_unlock)
        lockIconBtn.background = makeRoundedPill(
            if (prefs.layoutLocked) Color.parseColor("#D97706") else pillNeutral,
            9
        )
        lockIconBtn.setColorFilter(if (prefs.layoutLocked) Color.WHITE else palette.textPrimary, PorterDuff.Mode.SRC_IN)

        settingsIconBtn.background = makeRoundedPill(pillNeutral, 9)
        settingsIconBtn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)

        homeIconBtn.background = makeRoundedPill(pillNeutral, 9)
        homeIconBtn.setColorFilter(palette.textPrimary, PorterDuff.Mode.SRC_IN)

        refreshRecentAppsDock()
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

        val showDock = prefs.showDockBar
        dockContainer.visibility = if (showDock) View.VISIBLE else View.GONE

        // Kích thước Dock siêu gọn 3/5 (44dp dọc / 38dp ngang — đồng bộ iOS v1.6.26)
        val dockThickness = if (showDock) scaledDp(44) else 0
        val dockBottomH = if (showDock) scaledDp(38) else 0
        val dockPos = prefs.dockPosition
        val isHorizontalDock = (dockPos == DockPosition.BOTTOM)
        dockContainer.orientation = if (isHorizontalDock) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
        recentAppsContainer.orientation = if (isHorizontalDock) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
        bottomDockGroup.orientation = if (isHorizontalDock) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL

        val dockLp = FrameLayout.LayoutParams(
            if (isHorizontalDock) totalW else dockThickness,
            if (isHorizontalDock) dockBottomH else totalH
        )
        val contentW = if (isHorizontalDock) totalW else (totalW - dockThickness)
        val contentH = if (isHorizontalDock) (totalH - dockBottomH) else totalH
        val contentLeft = if (showDock && dockPos == DockPosition.LEFT) dockThickness else 0

        when (dockPos) {
            DockPosition.LEFT -> dockLp.gravity = Gravity.START or Gravity.TOP
            DockPosition.RIGHT -> dockLp.gravity = Gravity.END or Gravity.TOP
            DockPosition.BOTTOM -> dockLp.gravity = Gravity.BOTTOM or Gravity.START
        }

        dockContainer.layoutParams = dockLp

        val wsLp = FrameLayout.LayoutParams(contentW.coerceAtLeast(50), contentH.coerceAtLeast(50)).apply {
            leftMargin = contentLeft
            topMargin = 0
        }
        workspaceFrame.layoutParams = wsLp

        // Cập nhật hiển thị từng thành phần trên Dock theo Cài đặt
        clusterBox.visibility = if (prefs.showClockAndBattery) View.VISIBLE else View.GONE
        recentAppsContainer.visibility = if (prefs.showMediaControls) View.VISIBLE else View.GONE
        micIconBtn.visibility = if (prefs.showVoiceButton) View.VISIBLE else View.GONE
        lockIconBtn.visibility = if (prefs.showLockButton) View.VISIBLE else View.GONE
        ramBadge.visibility = if (prefs.isLowRamActive) View.VISIBLE else View.GONE

        val btnSize = scaledDp(30)
        val recentBtnSize = scaledDp(28)
        val gap = dp(3)

        if (isHorizontalDock) {
            clusterBox.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.MATCH_PARENT).apply {
                marginEnd = dp(4)
            }
            recentAppsContainer.layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f)
            bottomDockGroup.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.MATCH_PARENT)
            for (btn in recentAppBtns) {
                btn.layoutParams = LinearLayout.LayoutParams(recentBtnSize, recentBtnSize).apply {
                    marginStart = gap
                    marginEnd = gap
                }
            }
            for (btn in listOf(layoutIconBtn, micIconBtn, lockIconBtn, settingsIconBtn, homeIconBtn)) {
                btn.layoutParams = LinearLayout.LayoutParams(btnSize, btnSize).apply {
                    marginStart = gap
                }
            }
        } else {
            clusterBox.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = dp(4)
            }
            recentAppsContainer.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
            bottomDockGroup.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
            for (btn in recentAppBtns) {
                btn.layoutParams = LinearLayout.LayoutParams(recentBtnSize, recentBtnSize).apply {
                    topMargin = gap
                    bottomMargin = gap
                }
            }
            for (btn in listOf(layoutIconBtn, micIconBtn, lockIconBtn, settingsIconBtn, homeIconBtn)) {
                btn.layoutParams = LinearLayout.LayoutParams(btnSize, btnSize).apply {
                    topMargin = gap
                }
            }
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
                if (dividerIsVertical) dp(4) else dp(40),
                if (dividerIsVertical) dp(40) else dp(4),
                Gravity.CENTER
            )
            dividerHandle.bringToFront()
        } else {
            dividerHandle.visibility = View.GONE
        }
        dividerPreviewGuide.bringToFront()
        nowPlayingPill.bringToFront()
        hudPillView.bringToFront()
    }

    /**
     * Kéo thanh chia 2 pha siêu nhẹ (60 FPS trên mọi máy yếu):
     * - Khi đang kéo: chỉ di chuyển thanh dẫn hướng vàng kim + hiện % HUD, không relayout toàn màn hình.
     * - Khi thả tay: áp dụng tỷ lệ chia 1 lần duy nhất.
     */
    private fun handleDividerTouch(event: MotionEvent): Boolean {
        if (prefs.layoutLocked) return false
        val wsW = workspaceFrame.width.toFloat().coerceAtLeast(1f)
        val wsH = workspaceFrame.height.toFloat().coerceAtLeast(1f)
        val wsLoc = IntArray(2)
        workspaceFrame.getLocationOnScreen(wsLoc)

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                dividerDragging = true
                pendingDividerRatio = prefs.primarySplitRatio
                UiEffects.hapticTap(dividerHandle, prefs.hapticFeedbackEnabled)
                (dividerGrip.background as? GradientDrawable)?.setColor(Color.parseColor("#D4AF37"))
                updateDividerPreviewGuide(pendingDividerRatio, wsW.toInt(), wsH.toInt())
                dividerPreviewGuide.visibility = View.VISIBLE
                dividerPreviewGuide.bringToFront()
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                val ratio = if (dividerIsVertical) {
                    (event.rawX - wsLoc[0]) / wsW
                } else {
                    (event.rawY - wsLoc[1]) / wsH
                }.coerceIn(0.22f, 0.78f)
                pendingDividerRatio = ratio
                updateDividerPreviewGuide(ratio, wsW.toInt(), wsH.toInt())
                val pctA = (ratio * 100f).roundToInt()
                val pctB = 100 - pctA
                showHudPill(if (dividerIsVertical) "$pctA%  |  $pctB%" else "$pctA%  /  $pctB%")
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                dividerDragging = false
                dividerPreviewGuide.visibility = View.GONE
                (dividerGrip.background as? GradientDrawable)?.setColor(Color.parseColor("#94A3B8"))
                prefs.primarySplitRatio = pendingDividerRatio
                layoutDashboard(animatePanes = false)
                prefs.recordCurrentAsRecentSetup()
                return true
            }
        }
        return false
    }

    private fun updateDividerPreviewGuide(ratio: Float, wsW: Int, wsH: Int) {
        val pad = dp(8)
        val lineThick = dp(4)
        if (dividerIsVertical) {
            val x = (wsW * ratio).toInt().coerceIn(pad, (wsW - pad - lineThick).coerceAtLeast(pad))
            dividerPreviewGuide.layoutParams = FrameLayout.LayoutParams(
                lineThick,
                (wsH - pad * 2).coerceAtLeast(20)
            ).apply {
                leftMargin = x
                topMargin = pad
            }
        } else {
            val y = (wsH * ratio).toInt().coerceIn(pad, (wsH - pad - lineThick).coerceAtLeast(pad))
            dividerPreviewGuide.layoutParams = FrameLayout.LayoutParams(
                (wsW - pad * 2).coerceAtLeast(20),
                lineThick
            ).apply {
                leftMargin = pad
                topMargin = y
            }
        }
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
                        refreshRecentAppsDock()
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
            prefs.recordRecentApp(pkg)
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
        refreshRecentAppsDock()
        if (!launchedAny) {
            Toast.makeText(this, "Hãy chạm '+' trên các ô hoặc vuốt phải sang trái để thêm ứng dụng", Toast.LENGTH_SHORT).show()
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
            .setTitle("Chọn ứng dụng cho Ô ${paneIndex + 1} (${apps.size} app)")
            .setView(grid)
            .setNeutralButton("Lọc danh sách") { _, _ -> startActivity(Intent(this, AppSelectorActivity::class.java)) }
            .setNegativeButton("Đóng", null)
            .create()
        grid.adapter = QuickAppGridAdapter(apps, palette)
        grid.setOnItemClickListener { _, _, position, _ ->
            val picked = apps[position]
            prefs.setPanePackage(paneIndex, picked.packageName)
            prefs.recordRecentApp(picked.packageName)
            prefs.recordCurrentAsRecentSetup()
            paneViews[paneIndex].bindPackage(picked.packageName)
            refreshRecentAppsDock()
            dialog.dismiss()
        }
        dialog.show()
    }

    override fun onLaunchAppRequested(paneIndex: Int, packageName: String, screenBounds: Rect) {
        UiEffects.hapticTap(paneViews[paneIndex], prefs.hapticFeedbackEnabled)
        prefs.recordRecentApp(packageName)
        refreshRecentAppsDock()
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
                    layoutParams = LinearLayout.LayoutParams(dp(42), dp(42))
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
