package com.hobang.cardash.core

import android.app.ActivityManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import com.hobang.cardash.R
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.Calendar

enum class LayoutMode(
    val id: Int,
    val paneCount: Int,
    val displayName: String,
    val shortLabel: String,
    val defaultPrimaryRatio: Float
) {
    SINGLE_FULL(0, 1, "Toàn màn hình (1 App)", "[1]", 1.0f),
    SPLIT_HORIZONTAL(1, 2, "Chia đôi (Ngang)", "[1|2]", 0.50f),
    SPLIT_TOP_BOTTOM(2, 2, "Chia trên/dưới (Dọc)", "[1/2]", 0.50f),
    TRIPLE_LEFT_MAIN(3, 3, "3 App (1 Trái + 2 Phải)", "[1|2:3]", 0.60f),
    TRIPLE_TOP_MAIN(4, 3, "3 App (1 Trên + 2 Dưới)", "[1/2|3]", 0.55f),
    QUAD_GRID(5, 4, "Chia 4 ô (2x2)", "[2x2]", 0.50f);

    companion object {
        fun fromId(id: Int): LayoutMode = values().firstOrNull { it.id == id } ?: SPLIT_HORIZONTAL
    }
}

data class RecentSplitSetup(
    val layoutMode: LayoutMode,
    val primaryRatio: Float,
    val panePackages: List<String>,
    val timestamp: Long
)

enum class DockPosition(val id: Int, val label: String) {
    LEFT(0, "Cạnh trái"),
    BOTTOM(1, "Cạnh dưới"),
    RIGHT(2, "Cạnh phải");

    companion object {
        fun fromId(id: Int): DockPosition = values().firstOrNull { it.id == id } ?: LEFT
    }
}

enum class LowRamSetting(val id: Int, val label: String) {
    AUTO(0, "Tự động (Khuyên dùng)"),
    FORCE_ON(1, "Luôn bật (Máy yếu)"),
    OFF(2, "Tắt (Máy RAM cao ≥ 4GB)");

    companion object {
        fun fromId(id: Int): LowRamSetting = values().firstOrNull { it.id == id } ?: AUTO
    }
}

enum class ThemeMode(val id: Int, val label: String) {
    AUTO_DAY_NIGHT(0, "Tự động Ngày/Đêm (6h–18h Sáng)"),
    ALWAYS_DARK(1, "Luôn Tối (Dịu mắt ban đêm)"),
    ALWAYS_LIGHT(2, "Luôn Sáng (Chống chói ban ngày)");

    companion object {
        fun fromId(id: Int): ThemeMode = values().firstOrNull { it.id == id } ?: AUTO_DAY_NIGHT
    }
}

enum class UiScaleSize(val id: Int, val label: String, val multiplier: Float) {
    COMPACT(0, "Gọn (Điện thoại 5–6\")", 0.88f),
    STANDARD(1, "Tiêu chuẩn (7–8\")", 1.0f),
    LARGE_CAR(2, "Nút siêu to (Màn ô tô 9–12\")", 1.18f);

    companion object {
        fun fromId(id: Int): UiScaleSize = values().firstOrNull { it.id == id } ?: STANDARD
    }
}

data class ThemePalette(
    val isLight: Boolean,
    val bg: Int,
    val dockBg: Int,
    val surface: Int,
    val surfaceAlt: Int,
    val border: Int,
    val textPrimary: Int,
    val textSecondary: Int,
    val accent: Int,
    val accentGreen: Int,
    val danger: Int,
    val pillBg: Int
) {
    companion object {
        fun forMode(isLight: Boolean): ThemePalette = if (isLight) {
            ThemePalette(
                isLight = true,
                bg = Color.parseColor("#E6EAF2"),
                dockBg = Color.parseColor("#F5F7FB"),
                surface = Color.parseColor("#FFFFFF"),
                surfaceAlt = Color.parseColor("#EDF1F7"),
                border = Color.parseColor("#C7D0DF"),
                textPrimary = Color.parseColor("#11151F"),
                textSecondary = Color.parseColor("#546078"),
                accent = Color.parseColor("#1D6AE5"),
                accentGreen = Color.parseColor("#1B9C52"),
                danger = Color.parseColor("#C9342B"),
                pillBg = Color.parseColor("#DCE3F0")
            )
        } else {
            ThemePalette(
                isLight = false,
                bg = Color.parseColor("#0A0B0F"),
                dockBg = Color.parseColor("#101218"),
                surface = Color.parseColor("#14161D"),
                surfaceAlt = Color.parseColor("#1D202A"),
                border = Color.parseColor("#2E3342"),
                textPrimary = Color.parseColor("#F4F6FA"),
                textSecondary = Color.parseColor("#9AA2B5"),
                accent = Color.parseColor("#2474F5"),
                accentGreen = Color.parseColor("#2ECC71"),
                danger = Color.parseColor("#B83227"),
                pillBg = Color.parseColor("#232734")
            )
        }
    }
}

data class DrivingPreset(
    val index: Int,
    val name: String,
    val layoutMode: LayoutMode,
    val primaryRatio: Float,
    val panePackages: List<String>
)

class AppPrefs(context: Context) {

    private val appContext = context.applicationContext
    private val prefs: SharedPreferences =
        appContext.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)

    val deviceRamMB: Long
    val systemLowRamFlag: Boolean

    init {
        val am = appContext.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(memInfo)
        deviceRamMB = memInfo.totalMem / (1024L * 1024L)
        systemLowRamFlag = am?.isLowRamDevice == true
    }

    fun getAvailableRamMB(): Long {
        val am = appContext.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(memInfo)
        return memInfo.availMem / (1024L * 1024L)
    }

    var layoutMode: LayoutMode
        get() = LayoutMode.fromId(prefs.getInt(KEY_LAYOUT_MODE, LayoutMode.SPLIT_HORIZONTAL.id))
        set(value) = prefs.edit().putInt(KEY_LAYOUT_MODE, value.id).apply()

    var primarySplitRatio: Float
        get() = prefs.getFloat(KEY_PRIMARY_RATIO, 0.65f).coerceIn(0.22f, 0.78f)
        set(value) = prefs.edit().putFloat(KEY_PRIMARY_RATIO, value.coerceIn(0.22f, 0.78f)).apply()

    var secondarySplitRatio: Float
        get() = prefs.getFloat(KEY_SECONDARY_RATIO, 0.50f).coerceIn(0.25f, 0.75f)
        set(value) = prefs.edit().putFloat(KEY_SECONDARY_RATIO, value.coerceIn(0.25f, 0.75f)).apply()

    var dockPosition: DockPosition
        get() = DockPosition.fromId(prefs.getInt(KEY_DOCK_POS, DockPosition.LEFT.id))
        set(value) = prefs.edit().putInt(KEY_DOCK_POS, value.id).apply()

    var lowRamSetting: LowRamSetting
        get() = LowRamSetting.fromId(prefs.getInt(KEY_LOW_RAM, LowRamSetting.AUTO.id))
        set(value) = prefs.edit().putInt(KEY_LOW_RAM, value.id).apply()

    var themeMode: ThemeMode
        get() = ThemeMode.fromId(prefs.getInt(KEY_THEME_MODE, ThemeMode.AUTO_DAY_NIGHT.id))
        set(value) = prefs.edit().putInt(KEY_THEME_MODE, value.id).apply()

    var maxActivePanes: Int
        get() {
            val defaultCap = if (deviceRamMB in 1..2500 || systemLowRamFlag) 2 else 4
            return prefs.getInt(KEY_MAX_PANES, defaultCap).coerceIn(1, 4)
        }
        set(value) = prefs.edit().putInt(KEY_MAX_PANES, value.coerceIn(1, 4)).apply()

    var showPaneHeaders: Boolean
        get() = prefs.getBoolean(KEY_SHOW_HEADERS, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_HEADERS, value).apply()

    var allowAllApps: Boolean
        get() = prefs.getBoolean(KEY_ALLOW_ALL_APPS, true)
        set(value) = prefs.edit().putBoolean(KEY_ALLOW_ALL_APPS, value).apply()

    var useFreeformBounds: Boolean
        get() = prefs.getBoolean(KEY_FREEFORM_BOUNDS, true)
        set(value) = prefs.edit().putBoolean(KEY_FREEFORM_BOUNDS, value).apply()

    var keepScreenOn: Boolean
        get() = prefs.getBoolean(KEY_KEEP_SCREEN_ON, true)
        set(value) = prefs.edit().putBoolean(KEY_KEEP_SCREEN_ON, value).apply()

    var floatingDockEnabled: Boolean
        get() = prefs.getBoolean(KEY_FLOATING_DOCK, false)
        set(value) = prefs.edit().putBoolean(KEY_FLOATING_DOCK, value).apply()

    // --- Các tính năng nâng cao cho lái xe ---
    var layoutLocked: Boolean
        get() = prefs.getBoolean(KEY_LAYOUT_LOCKED, false)
        set(value) = prefs.edit().putBoolean(KEY_LAYOUT_LOCKED, value).apply()

    var showGpsSpeed: Boolean
        get() = prefs.getBoolean(KEY_SHOW_GPS_SPEED, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_GPS_SPEED, value).apply()

    var showMediaControls: Boolean
        get() = prefs.getBoolean(KEY_SHOW_MEDIA_CONTROLS, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_MEDIA_CONTROLS, value).apply()

    var autoStartOnCarPower: Boolean
        get() = prefs.getBoolean(KEY_AUTO_START_POWER, true)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_START_POWER, value).apply()

    var deepSleepOnPowerOff: Boolean
        get() = prefs.getBoolean(KEY_DEEP_SLEEP_POWER_OFF, true)
        set(value) = prefs.edit().putBoolean(KEY_DEEP_SLEEP_POWER_OFF, value).apply()

    var antiFreezeWatchdog: Boolean
        get() = prefs.getBoolean(KEY_ANTI_FREEZE, true)
        set(value) = prefs.edit().putBoolean(KEY_ANTI_FREEZE, value).apply()

    // --- Tùy chọn hoàn thiện v1.3 ---
    var immersiveFullscreen: Boolean
        get() = prefs.getBoolean(KEY_IMMERSIVE, true)
        set(value) = prefs.edit().putBoolean(KEY_IMMERSIVE, value).apply()

    var forceLandscape: Boolean
        get() = prefs.getBoolean(KEY_FORCE_LANDSCAPE, false)
        set(value) = prefs.edit().putBoolean(KEY_FORCE_LANDSCAPE, value).apply()

    var autoLaunchAppsOnStart: Boolean
        get() = prefs.getBoolean(KEY_AUTO_LAUNCH_START, false)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_LAUNCH_START, value).apply()

    var hapticFeedbackEnabled: Boolean
        get() = prefs.getBoolean(KEY_HAPTIC, true)
        set(value) = prefs.edit().putBoolean(KEY_HAPTIC, value).apply()

    var thermalGuardEnabled: Boolean
        get() = prefs.getBoolean(KEY_THERMAL_GUARD, true)
        set(value) = prefs.edit().putBoolean(KEY_THERMAL_GUARD, value).apply()

    var animationsEnabled: Boolean
        get() = prefs.getBoolean(KEY_ANIMATIONS, true) && !isLowRamActive
        set(value) = prefs.edit().putBoolean(KEY_ANIMATIONS, value).apply()

    // --- Tùy chọn trải nghiệm đỉnh cao v1.4 ---
    var drivingGesturesEnabled: Boolean
        get() = prefs.getBoolean(KEY_DRIVING_GESTURES, true)
        set(value) = prefs.edit().putBoolean(KEY_DRIVING_GESTURES, value).apply()

    var showNowPlayingBar: Boolean
        get() = prefs.getBoolean(KEY_SHOW_NOW_PLAYING, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_NOW_PLAYING, value).apply()

    var autoParkingPinEnabled: Boolean
        get() = prefs.getBoolean(KEY_AUTO_PARKING_PIN, true)
        set(value) = prefs.edit().putBoolean(KEY_AUTO_PARKING_PIN, value).apply()

    var uiScaleSize: UiScaleSize
        get() = UiScaleSize.fromId(prefs.getInt(KEY_UI_SCALE, UiScaleSize.STANDARD.id))
        set(value) = prefs.edit().putInt(KEY_UI_SCALE, value.id).apply()

    // --- Đồng bộ tính năng HoBang v1.6.26 (Dock 3/5 trong suốt, Ảnh nền, 3 app gần nhất, Vuốt mở app) ---
    var dockTransparent: Boolean
        get() = prefs.getBoolean(KEY_DOCK_TRANSPARENT, true)
        set(value) = prefs.edit().putBoolean(KEY_DOCK_TRANSPARENT, value).apply()

    var showDockBar: Boolean
        get() = prefs.getBoolean(KEY_SHOW_DOCK_BAR, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_DOCK_BAR, value).apply()

    var showClockAndBattery: Boolean
        get() = prefs.getBoolean(KEY_SHOW_CLOCK_BATTERY, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_CLOCK_BATTERY, value).apply()

    var showVoiceButton: Boolean
        get() = prefs.getBoolean(KEY_SHOW_VOICE_BTN, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_VOICE_BTN, value).apply()

    var showLockButton: Boolean
        get() = prefs.getBoolean(KEY_SHOW_LOCK_BTN, true)
        set(value) = prefs.edit().putBoolean(KEY_SHOW_LOCK_BTN, value).apply()

    var swipeLeftAllAppsEnabled: Boolean
        get() = prefs.getBoolean(KEY_SWIPE_LEFT_APPS, true)
        set(value) = prefs.edit().putBoolean(KEY_SWIPE_LEFT_APPS, value).apply()

    var wallpaperEnabled: Boolean
        get() = prefs.getBoolean(KEY_WALLPAPER_ENABLED, false)
        set(value) = prefs.edit().putBoolean(KEY_WALLPAPER_ENABLED, value).apply()

    var wallpaperDimLevel: Int
        get() = prefs.getInt(KEY_WALLPAPER_DIM, 45).coerceIn(0, 80)
        set(value) = prefs.edit().putInt(KEY_WALLPAPER_DIM, value.coerceIn(0, 80)).apply()

    fun getRecentAppPackages(): List<String> {
        val raw = prefs.getString(KEY_RECENT_APPS, null)
        val result = ArrayList<String>(3)
        if (!raw.isNullOrBlank()) {
            for (pkg in raw.split("|")) {
                val clean = pkg.trim()
                if (clean.isNotEmpty() && !result.contains(clean)) {
                    result.add(clean)
                    if (result.size >= 3) break
                }
            }
        }
        return result
    }

    fun recordRecentApp(packageName: String?) {
        if (packageName.isNullOrBlank()) return
        val list = getRecentAppPackages().toMutableList()
        list.remove(packageName)
        list.add(0, packageName)
        val trimmed = list.take(3)
        prefs.edit().putString(KEY_RECENT_APPS, trimmed.joinToString("|")).apply()
    }

    fun customWallpaperFile(): File = File(appContext.filesDir, "hobang_custom_wallpaper.jpg")

    fun hasActiveCustomWallpaper(): Boolean = wallpaperEnabled && customWallpaperFile().exists()

    fun saveCustomWallpaperFromUri(uri: Uri): Boolean {
        return try {
            val cr = appContext.contentResolver
            val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            cr.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, boundsOpts) }
            val srcW = boundsOpts.outWidth
            val srcH = boundsOpts.outHeight
            if (srcW <= 0 || srcH <= 0) return false

            var sample = 1
            val maxDim = 1280
            while ((srcW / sample) > maxDim * 2 || (srcH / sample) > maxDim * 2) {
                sample *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            val decoded = cr.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, decodeOpts)
            } ?: return false

            val outFile = customWallpaperFile()
            FileOutputStream(outFile).use { fos ->
                decoded.compress(Bitmap.CompressFormat.JPEG, 88, fos)
            }
            decoded.recycle()
            wallpaperEnabled = true
            clearWallpaperCache()
            true
        } catch (_: Exception) {
            false
        }
    }

    fun clearCustomWallpaper() {
        try {
            val f = customWallpaperFile()
            if (f.exists()) f.delete()
        } catch (_: Exception) {}
        wallpaperEnabled = false
        clearWallpaperCache()
    }

    fun loadWallpaperBitmap(targetW: Int = 1280, targetH: Int = 720): Bitmap? {
        val custom = hasActiveCustomWallpaper()
        val f = customWallpaperFile()
        val cacheKey = if (custom) "custom:${f.lastModified()}" else "default"
        if (cachedWallpaperKey == cacheKey && cachedWallpaperBitmap?.isRecycled == false) {
            return cachedWallpaperBitmap
        }
        return try {
            val reqW = targetW.coerceIn(480, 1440)
            val reqH = targetH.coerceIn(320, 1080)
            val bmp = if (custom) {
                val bOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(f.absolutePath, bOpts)
                var sample = 1
                while ((bOpts.outWidth / sample) > reqW * 2 || (bOpts.outHeight / sample) > reqH * 2) {
                    sample *= 2
                }
                BitmapFactory.decodeFile(f.absolutePath, BitmapFactory.Options().apply {
                    inSampleSize = sample
                    inPreferredConfig = Bitmap.Config.RGB_565
                })
            } else {
                BitmapFactory.decodeResource(
                    appContext.resources,
                    R.drawable.hobang_default_wallpaper,
                    BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.RGB_565 }
                )
            }
            if (bmp != null) {
                cachedWallpaperKey = cacheKey
                cachedWallpaperBitmap = bmp
            }
            bmp
        } catch (_: Exception) {
            null
        }
    }

    // Tọa độ GPS vị trí đỗ xe cuối cùng
    fun saveParkingLocation(lat: Double, lon: Double) {
        prefs.edit()
            .putString(KEY_PARK_LAT, lat.toString())
            .putString(KEY_PARK_LON, lon.toString())
            .putLong(KEY_PARK_TIME, System.currentTimeMillis())
            .apply()
    }

    fun getParkingLocation(): Triple<Double, Double, Long>? {
        val lat = prefs.getString(KEY_PARK_LAT, null)?.toDoubleOrNull() ?: return null
        val lon = prefs.getString(KEY_PARK_LON, null)?.toDoubleOrNull() ?: return null
        val time = prefs.getLong(KEY_PARK_TIME, 0L)
        return Triple(lat, lon, time)
    }

    // Xuất / Nhập toàn bộ cấu hình HoBang dạng JSON thuần (không cần thư viện ngoài)
    fun exportToJson(): String {
        val root = JSONObject()
        root.put("version", 14)
        root.put("layoutMode", layoutMode.id)
        root.put("primaryRatio", primarySplitRatio.toDouble())
        root.put("dockPosition", dockPosition.id)
        root.put("themeMode", themeMode.id)
        root.put("uiScaleSize", uiScaleSize.id)
        root.put("lowRamSetting", lowRamSetting.id)
        root.put("maxActivePanes", maxActivePanes)
        root.put("showPaneHeaders", showPaneHeaders)
        root.put("showGpsSpeed", showGpsSpeed)
        root.put("showMediaControls", showMediaControls)
        root.put("showNowPlayingBar", showNowPlayingBar)
        root.put("drivingGesturesEnabled", drivingGesturesEnabled)
        root.put("autoStartOnCarPower", autoStartOnCarPower)
        root.put("deepSleepOnPowerOff", deepSleepOnPowerOff)
        root.put("autoParkingPinEnabled", autoParkingPinEnabled)
        root.put("dockTransparent", dockTransparent)
        root.put("showDockBar", showDockBar)
        root.put("showClockAndBattery", showClockAndBattery)
        root.put("showVoiceButton", showVoiceButton)
        root.put("showLockButton", showLockButton)
        root.put("swipeLeftAllAppsEnabled", swipeLeftAllAppsEnabled)
        root.put("wallpaperEnabled", wallpaperEnabled)
        root.put("wallpaperDimLevel", wallpaperDimLevel)

        val enabledArr = JSONArray()
        getEnabledPackages().forEach { enabledArr.put(it) }
        root.put("enabledPackages", enabledArr)

        val panesArr = JSONArray()
        for (i in 0 until 4) panesArr.put(getPanePackage(i).orEmpty())
        root.put("panePackages", panesArr)

        val presetsArr = JSONArray()
        for (i in 0 until 3) {
            val p = getPreset(i)
            val obj = JSONObject()
            obj.put("layout", p.layoutMode.id)
            obj.put("ratio", p.primaryRatio.toDouble())
            obj.put("apps", p.panePackages.joinToString("|"))
            presetsArr.put(obj)
        }
        root.put("presets", presetsArr)
        return root.toString(2)
    }

    fun importFromJson(rawJson: String): Boolean {
        return try {
            val root = JSONObject(rawJson)
            if (root.has("layoutMode")) layoutMode = LayoutMode.fromId(root.getInt("layoutMode"))
            if (root.has("primaryRatio")) primarySplitRatio = root.getDouble("primaryRatio").toFloat()
            if (root.has("dockPosition")) dockPosition = DockPosition.fromId(root.getInt("dockPosition"))
            if (root.has("themeMode")) themeMode = ThemeMode.fromId(root.getInt("themeMode"))
            if (root.has("uiScaleSize")) uiScaleSize = UiScaleSize.fromId(root.getInt("uiScaleSize"))
            if (root.has("lowRamSetting")) lowRamSetting = LowRamSetting.fromId(root.getInt("lowRamSetting"))
            if (root.has("maxActivePanes")) maxActivePanes = root.getInt("maxActivePanes")
            if (root.has("showPaneHeaders")) showPaneHeaders = root.getBoolean("showPaneHeaders")
            if (root.has("showGpsSpeed")) showGpsSpeed = root.getBoolean("showGpsSpeed")
            if (root.has("showMediaControls")) showMediaControls = root.getBoolean("showMediaControls")
            if (root.has("showNowPlayingBar")) showNowPlayingBar = root.getBoolean("showNowPlayingBar")
            if (root.has("drivingGesturesEnabled")) drivingGesturesEnabled = root.getBoolean("drivingGesturesEnabled")
            if (root.has("autoStartOnCarPower")) autoStartOnCarPower = root.getBoolean("autoStartOnCarPower")
            if (root.has("deepSleepOnPowerOff")) deepSleepOnPowerOff = root.getBoolean("deepSleepOnPowerOff")
            if (root.has("autoParkingPinEnabled")) autoParkingPinEnabled = root.getBoolean("autoParkingPinEnabled")
            if (root.has("dockTransparent")) dockTransparent = root.getBoolean("dockTransparent")
            if (root.has("showDockBar")) showDockBar = root.getBoolean("showDockBar")
            if (root.has("showClockAndBattery")) showClockAndBattery = root.getBoolean("showClockAndBattery")
            if (root.has("showVoiceButton")) showVoiceButton = root.getBoolean("showVoiceButton")
            if (root.has("showLockButton")) showLockButton = root.getBoolean("showLockButton")
            if (root.has("swipeLeftAllAppsEnabled")) swipeLeftAllAppsEnabled = root.getBoolean("swipeLeftAllAppsEnabled")
            if (root.has("wallpaperEnabled")) wallpaperEnabled = root.getBoolean("wallpaperEnabled")
            if (root.has("wallpaperDimLevel")) wallpaperDimLevel = root.getInt("wallpaperDimLevel")

            root.optJSONArray("enabledPackages")?.let { arr ->
                val set = HashSet<String>()
                for (i in 0 until arr.length()) set.add(arr.getString(i))
                prefs.edit().putStringSet(KEY_ENABLED_PACKAGES, set).apply()
            }
            root.optJSONArray("panePackages")?.let { arr ->
                for (i in 0 until minOf(4, arr.length())) setPanePackage(i, arr.getString(i))
            }
            root.optJSONArray("presets")?.let { arr ->
                val ed = prefs.edit()
                for (i in 0 until minOf(3, arr.length())) {
                    val obj = arr.getJSONObject(i)
                    ed.putInt("${KEY_PRESET_PREFIX}${i}_layout", obj.optInt("layout", 2))
                    ed.putFloat("${KEY_PRESET_PREFIX}${i}_ratio", obj.optDouble("ratio", 0.65).toFloat())
                    ed.putString("${KEY_PRESET_PREFIX}${i}_apps", obj.optString("apps", ""))
                }
                ed.apply()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    val isLowRamActive: Boolean
        get() = when (lowRamSetting) {
            LowRamSetting.FORCE_ON -> true
            LowRamSetting.OFF -> false
            LowRamSetting.AUTO -> systemLowRamFlag || (deviceRamMB in 1..2500)
        }

    val effectiveMaxPanes: Int
        get() = if (isLowRamActive) minOf(maxActivePanes, 2) else maxActivePanes

    val isLightThemeNow: Boolean
        get() = when (themeMode) {
            ThemeMode.ALWAYS_LIGHT -> true
            ThemeMode.ALWAYS_DARK -> false
            ThemeMode.AUTO_DAY_NIGHT -> {
                val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
                hour in 6..17
            }
        }

    fun currentPalette(): ThemePalette = ThemePalette.forMode(isLightThemeNow)

    fun getEnabledPackages(): MutableSet<String> {
        val stored = prefs.getStringSet(KEY_ENABLED_PACKAGES, null)
        return if (stored != null) {
            HashSet(stored)
        } else {
            hashSetOf(
                "com.google.android.apps.maps",
                "vn.vietmap.live",
                "com.google.android.youtube",
                "com.spotify.music",
                "com.zing.mp3",
                "com.android.chrome"
            )
        }
    }

    fun setPackageEnabled(packageName: String, enabled: Boolean) {
        val set = getEnabledPackages()
        if (enabled) set.add(packageName) else set.remove(packageName)
        prefs.edit().putStringSet(KEY_ENABLED_PACKAGES, set).apply()
    }

    fun isPackageAllowed(packageName: String): Boolean {
        if (allowAllApps) return true
        return getEnabledPackages().contains(packageName)
    }

    fun getPanePackage(paneIndex: Int): String? {
        if (paneIndex !in 0..3) return null
        val pkg = prefs.getString("${KEY_PANE_PREFIX}$paneIndex", null)
        return if (pkg.isNullOrBlank()) null else pkg
    }

    fun setPanePackage(paneIndex: Int, packageName: String?) {
        if (paneIndex !in 0..3) return
        prefs.edit().putString("${KEY_PANE_PREFIX}$paneIndex", packageName ?: "").apply()
    }

    fun swapPanes(indexA: Int, indexB: Int) {
        if (indexA !in 0..3 || indexB !in 0..3 || indexA == indexB) return
        val pkgA = getPanePackage(indexA)
        val pkgB = getPanePackage(indexB)
        setPanePackage(indexA, pkgB)
        setPanePackage(indexB, pkgA)
    }

    // Tỉ lệ hiển thị (Zoom / Scale) riêng cho từng ô: 100% -> 90% -> 75%
    fun getPaneScalePercent(paneIndex: Int): Int {
        if (paneIndex !in 0..3) return 100
        return prefs.getInt("${KEY_PANE_SCALE_PREFIX}$paneIndex", 100)
    }

    fun cyclePaneScalePercent(paneIndex: Int): Int {
        val current = getPaneScalePercent(paneIndex)
        val next = when {
            current >= 100 -> 90
            current >= 90 -> 75
            else -> 100
        }
        prefs.edit().putInt("${KEY_PANE_SCALE_PREFIX}$paneIndex", next).apply()
        return next
    }

    // 3 Bộ kịch bản 1 chạm (Đi đường / Giải trí / Đa nhiệm)
    fun getPreset(index: Int): DrivingPreset {
        val defaults = listOf(
            DrivingPreset(
                0,
                "Đi đường",
                LayoutMode.SPLIT_HORIZONTAL,
                0.65f,
                listOf("com.google.android.apps.maps", "com.zing.mp3", "", "")
            ),
            DrivingPreset(
                1,
                "Giải trí",
                LayoutMode.SINGLE_FULL,
                1.0f,
                listOf("com.google.android.youtube", "", "", "")
            ),
            DrivingPreset(
                2,
                "Đa nhiệm",
                LayoutMode.TRIPLE_LEFT_MAIN,
                0.60f,
                listOf("com.google.android.apps.maps", "com.google.android.youtube", "com.spotify.music", "")
            )
        )
        val def = defaults[index.coerceIn(0, 2)]
        val savedLayout = prefs.getInt("${KEY_PRESET_PREFIX}${index}_layout", def.layoutMode.id)
        val savedRatio = prefs.getFloat("${KEY_PRESET_PREFIX}${index}_ratio", def.primaryRatio)
        val savedAppsRaw = prefs.getString("${KEY_PRESET_PREFIX}${index}_apps", null)
        val apps = if (savedAppsRaw != null) {
            val split = savedAppsRaw.split("|")
            List(4) { i -> split.getOrNull(i).orEmpty() }
        } else {
            def.panePackages
        }
        return DrivingPreset(index, def.name, LayoutMode.fromId(savedLayout), savedRatio, apps)
    }

    fun applyPreset(index: Int) {
        val preset = getPreset(index)
        layoutMode = preset.layoutMode
        primarySplitRatio = preset.primaryRatio
        for (i in 0 until 4) {
            setPanePackage(i, preset.panePackages.getOrNull(i))
        }
    }

    fun saveCurrentToPreset(index: Int) {
        val appsStr = (0 until 4).joinToString("|") { getPanePackage(it).orEmpty() }
        prefs.edit()
            .putInt("${KEY_PRESET_PREFIX}${index}_layout", layoutMode.id)
            .putFloat("${KEY_PRESET_PREFIX}${index}_ratio", primarySplitRatio)
            .putString("${KEY_PRESET_PREFIX}${index}_apps", appsStr)
            .apply()
    }

    // --- Lịch sử setup chia màn hình gần nhất (lưu tối đa 4 setup gần nhất) ---
    fun getRecentSetups(): List<RecentSplitSetup> {
        val raw = prefs.getString(KEY_RECENT_SETUPS, null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            val list = ArrayList<RecentSplitSetup>(arr.length())
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                val mode = LayoutMode.fromId(obj.optInt("layout", LayoutMode.SPLIT_HORIZONTAL.id))
                val ratio = obj.optDouble("ratio", 0.50).toFloat().coerceIn(0.22f, 0.78f)
                val appsRaw = obj.optString("apps", "")
                val parts = appsRaw.split("|")
                val pkgs = List(4) { idx -> parts.getOrNull(idx).orEmpty() }
                val ts = obj.optLong("ts", 0L)
                list.add(RecentSplitSetup(mode, ratio, pkgs, ts))
            }
            list
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun recordCurrentAsRecentSetup() {
        val mode = layoutMode
        val ratio = primarySplitRatio
        val currentPkgs = List(4) { i -> getPanePackage(i).orEmpty() }
        val activeSlice = currentPkgs.take(mode.paneCount)
        // Chỉ lưu khi có ít nhất 1 ứng dụng đang được gán trong bố cục
        if (activeSlice.all { it.isBlank() }) return

        val roundedRatio = (ratio * 20).toInt() / 20f // Làm tròn bước 5% để tránh trùng lặp vụn
        val currentList = getRecentSetups().toMutableList()

        // Xóa bản cũ nếu trùng kiểu chia + danh sách app + tỷ lệ gần giống
        currentList.removeAll { existing ->
            existing.layoutMode == mode &&
                existing.panePackages.take(mode.paneCount) == activeSlice &&
                kotlin.math.abs(existing.primaryRatio - ratio) < 0.04f
        }

        currentList.add(0, RecentSplitSetup(mode, roundedRatio, currentPkgs, System.currentTimeMillis()))
        val trimmed = currentList.take(4)

        val arr = JSONArray()
        for (item in trimmed) {
            val obj = JSONObject()
            obj.put("layout", item.layoutMode.id)
            obj.put("ratio", item.primaryRatio.toDouble())
            obj.put("apps", item.panePackages.joinToString("|"))
            obj.put("ts", item.timestamp)
            arr.put(obj)
        }
        prefs.edit().putString(KEY_RECENT_SETUPS, arr.toString()).apply()
    }

    fun applyRecentSetup(setup: RecentSplitSetup) {
        layoutMode = setup.layoutMode
        primarySplitRatio = setup.primaryRatio
        for (i in 0 until 4) {
            setPanePackage(i, setup.panePackages.getOrNull(i))
        }
        recordCurrentAsRecentSetup()
    }

    companion object {
        private const val PREF_NAME = "hobang_prefs"
        private const val KEY_LAYOUT_MODE = "layout_mode"
        private const val KEY_PRIMARY_RATIO = "primary_ratio"
        private const val KEY_SECONDARY_RATIO = "secondary_ratio"
        private const val KEY_DOCK_POS = "dock_position"
        private const val KEY_LOW_RAM = "low_ram_setting"
        private const val KEY_THEME_MODE = "theme_mode"
        private const val KEY_MAX_PANES = "max_active_panes"
        private const val KEY_SHOW_HEADERS = "show_headers"
        private const val KEY_ALLOW_ALL_APPS = "allow_all_apps"
        private const val KEY_FREEFORM_BOUNDS = "freeform_bounds"
        private const val KEY_KEEP_SCREEN_ON = "keep_screen_on"
        private const val KEY_FLOATING_DOCK = "floating_dock"
        private const val KEY_LAYOUT_LOCKED = "layout_locked"
        private const val KEY_SHOW_GPS_SPEED = "show_gps_speed"
        private const val KEY_SHOW_MEDIA_CONTROLS = "show_media_controls"
        private const val KEY_AUTO_START_POWER = "auto_start_power"
        private const val KEY_DEEP_SLEEP_POWER_OFF = "deep_sleep_power_off"
        private const val KEY_ANTI_FREEZE = "anti_freeze_watchdog"
        private const val KEY_IMMERSIVE = "immersive_fullscreen"
        private const val KEY_FORCE_LANDSCAPE = "force_landscape"
        private const val KEY_AUTO_LAUNCH_START = "auto_launch_start"
        private const val KEY_HAPTIC = "haptic_feedback"
        private const val KEY_THERMAL_GUARD = "thermal_guard"
        private const val KEY_ANIMATIONS = "ui_animations"
        private const val KEY_DRIVING_GESTURES = "driving_gestures"
        private const val KEY_SHOW_NOW_PLAYING = "show_now_playing"
        private const val KEY_AUTO_PARKING_PIN = "auto_parking_pin"
        private const val KEY_UI_SCALE = "ui_scale_size"
        private const val KEY_PARK_LAT = "park_lat"
        private const val KEY_PARK_LON = "park_lon"
        private const val KEY_PARK_TIME = "park_time"
        private const val KEY_RECENT_SETUPS = "recent_split_setups"
        private const val KEY_ENABLED_PACKAGES = "enabled_packages"
        private const val KEY_PANE_PREFIX = "pane_pkg_"
        private const val KEY_PANE_SCALE_PREFIX = "pane_scale_"
        private const val KEY_PRESET_PREFIX = "preset_"
        private const val KEY_DOCK_TRANSPARENT = "dock_transparent"
        private const val KEY_SHOW_DOCK_BAR = "show_dock_bar"
        private const val KEY_SHOW_CLOCK_BATTERY = "show_clock_battery"
        private const val KEY_SHOW_VOICE_BTN = "show_voice_btn"
        private const val KEY_SHOW_LOCK_BTN = "show_lock_btn"
        private const val KEY_SWIPE_LEFT_APPS = "swipe_left_apps"
        private const val KEY_WALLPAPER_ENABLED = "wallpaper_enabled"
        private const val KEY_WALLPAPER_DIM = "wallpaper_dim"
        private const val KEY_RECENT_APPS = "recent_app_packages"

        @Volatile
        private var cachedWallpaperKey: String? = null
        @Volatile
        private var cachedWallpaperBitmap: Bitmap? = null

        fun clearWallpaperCache() {
            cachedWallpaperKey = null
            cachedWallpaperBitmap = null
        }
    }
}
