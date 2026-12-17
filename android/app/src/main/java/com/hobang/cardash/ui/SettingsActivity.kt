package com.hobang.cardash.ui

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.DockPosition
import com.hobang.cardash.core.DrivingToolsHelper
import com.hobang.cardash.core.LayoutMode
import com.hobang.cardash.core.LowRamSetting
import com.hobang.cardash.core.ThemeMode
import com.hobang.cardash.core.ThemePalette
import com.hobang.cardash.core.UiScaleSize
import com.hobang.cardash.core.UpdateChecker
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class SettingsActivity : AppCompatActivity() {

    private lateinit var prefs: AppPrefs
    private lateinit var contentCol: LinearLayout
    private lateinit var palette: ThemePalette

    private val density by lazy { resources.displayMetrics.density }
    private fun dp(v: Int): Int = (v * density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = AppPrefs(this)
        rebuildScreen()
    }

    override fun onResume() {
        super.onResume()
        rebuildScreen()
    }

    private fun rebuildScreen() {
        palette = prefs.currentPalette()

        val scroll = ScrollView(this).apply {
            setBackgroundColor(palette.bg)
        }

        contentCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(14), dp(16), dp(28))
        }

        // Top Bar
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(14) }
        }

        val backBtn = TextView(this).apply {
            text = "← Quay lại"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            background = GradientDrawable().apply {
                setColor(palette.accent)
                cornerRadius = dp(8).toFloat()
            }
            setPadding(dp(14), dp(8), dp(14), dp(8))
            setOnClickListener { finish() }
        }

        val title = TextView(this).apply {
            text = "Cài đặt HoBang"
            setTextColor(palette.textPrimary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(12)
            }
        }

        topBar.addView(backBtn)
        topBar.addView(title)
        contentCol.addView(topBar)

        // Banner trạng thái thiết bị
        val ramStatus = TextView(this).apply {
            val modeText = if (prefs.isLowRamActive) {
                "Đang bật Chế độ Siêu Nhẹ (tối ưu máy yếu)"
            } else {
                "Chế độ Hiệu năng Đầy đủ"
            }
            val avail = prefs.getAvailableRamMB()
            val verName = UpdateChecker.getCurrentVersionName(this@SettingsActivity)
            text = "HoBang v$verName • Tổng RAM: ${prefs.deviceRamMB} MB (Trống ~${avail} MB)\n$modeText"
            setTextColor(palette.textPrimary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            background = GradientDrawable().apply {
                setColor(palette.surface)
                cornerRadius = dp(10).toFloat()
                setStroke(dp(1), palette.accent)
            }
            setPadding(dp(14), dp(12), dp(14), dp(12))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(14) }
        }
        contentCol.addView(ramStatus)

        addSectionHeader("Ứng dụng trên HoBang")
        addActionRow(
            title = "Chọn ứng dụng Android cho HoBang",
            subtitle = "Thêm YouTube, Google Maps, Vietmap, Zing MP3... vào các ô chia màn hình"
        ) {
            startActivity(Intent(this, AppSelectorActivity::class.java))
        }
        addSwitchRow(
            title = "Hiển thị tất cả ứng dụng trên máy",
            subtitle = "Tắt để chỉ hiện danh sách bạn tự chọn ở mục trên",
            checked = prefs.allowAllApps
        ) {
            prefs.allowAllApps = it
        }

        addSectionHeader("Giao diện Ngày/Đêm & Chia màn hình")
        addActionRow(
            title = "Giao diện Sáng / Tối",
            subtitle = prefs.themeMode.label
        ) {
            val modes = ThemeMode.values()
            val names = modes.map { it.label }.toTypedArray()
            AlertDialog.Builder(this)
                .setTitle("Chế độ Sáng / Tối")
                .setItems(names) { _, which ->
                    prefs.themeMode = modes[which]
                    rebuildScreen()
                }
                .show()
        }

        addActionRow(
            title = "Kiểu chia màn hình mặc định",
            subtitle = "${prefs.layoutMode.shortLabel}  ${prefs.layoutMode.displayName}"
        ) {
            val modes = LayoutMode.values()
            val names = modes.map { "${it.shortLabel}  ${it.displayName}" }.toTypedArray()
            AlertDialog.Builder(this)
                .setTitle("Chọn kiểu chia màn hình")
                .setItems(names) { _, which ->
                    prefs.layoutMode = modes[which]
                    prefs.primarySplitRatio = modes[which].defaultPrimaryRatio
                    rebuildScreen()
                }
                .show()
        }

        addActionRow(
            title = "Vị trí thanh điều khiển",
            subtitle = prefs.dockPosition.label
        ) {
            val positions = DockPosition.values()
            val names = positions.map { it.label }.toTypedArray()
            AlertDialog.Builder(this)
                .setTitle("Vị trí thanh điều khiển")
                .setItems(names) { _, which ->
                    prefs.dockPosition = positions[which]
                    rebuildScreen()
                }
                .show()
        }

        addActionRow(
            title = "Cỡ nút bấm theo kích thước màn hình",
            subtitle = prefs.uiScaleSize.label
        ) {
            val sizes = UiScaleSize.values()
            val names = sizes.map { it.label }.toTypedArray()
            AlertDialog.Builder(this)
                .setTitle("Chọn cỡ nút bấm")
                .setItems(names) { _, which ->
                    prefs.uiScaleSize = sizes[which]
                    rebuildScreen()
                }
                .show()
        }

        addSwitchRow(
            title = "Hiện thanh tiêu đề trên mỗi ô",
            subtitle = "Chạm đúp thanh tiêu đề để phóng to/thu nhỏ ô • Bấm nút % để đổi tỉ lệ hiển thị",
            checked = prefs.showPaneHeaders
        ) {
            prefs.showPaneHeaders = it
        }

        addSwitchRow(
            title = "Khóa bố cục chống chạm nhầm",
            subtitle = "Khóa thanh kéo chia ô và nút đổi app khi xe chạy đường xóc",
            checked = prefs.layoutLocked
        ) {
            prefs.layoutLocked = it
        }

        addSectionHeader("Tiện ích lái xe trên thanh điều khiển")
        addSwitchRow(
            title = "Hiện tốc độ GPS (km/h)",
            subtitle = "Hiển thị tốc độ di chuyển thực tế ngay dưới đồng hồ (siêu nhẹ)",
            checked = prefs.showGpsSpeed
        ) {
            prefs.showGpsSpeed = it
        }

        addSwitchRow(
            title = "Hiện nút điều khiển nhạc gọn (⏮ ⏯ ⏭)",
            subtitle = "Chuyển bài Zing MP3 / Spotify / YouTube ngay trên thanh điều khiển",
            checked = prefs.showMediaControls
        ) {
            prefs.showMediaControls = it
        }

        addSwitchRow(
            title = "Hiện tên bài hát đang phát (Now Playing Mini)",
            subtitle = "Hiển thị tên bài hát từ Zing MP3 / Spotify ở mép dưới màn hình",
            checked = prefs.showNowPlayingBar
        ) {
            prefs.showNowPlayingBar = it
        }

        addActionRow(
            title = "Cấp quyền đọc tên bài hát đang phát (Notification Access)",
            subtitle = "Bật HoBang trong mục Truy cập thông báo để hiển thị tên bài hát trực tiếp"
        ) {
            try {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            } catch (_: Exception) {
                Toast.makeText(this, "Vào Cài đặt Android -> Quyền truy cập thông báo -> Bật HoBang", Toast.LENGTH_LONG).show()
            }
        }

        addSwitchRow(
            title = "Cử chỉ lái xe không cần nhìn (Blind Gestures)",
            subtitle = "Vuốt mép trái: Độ sáng • Vuốt mép phải: Âm lượng • Vuốt 2 ngón: Chuyển bài nhạc",
            checked = prefs.drivingGesturesEnabled
        ) {
            prefs.drivingGesturesEnabled = it
        }

        addSwitchRow(
            title = "Tự lưu vị trí đỗ xe khi tắt máy xe (Auto Parking Pin)",
            subtitle = "Tự ghi lại tọa độ GPS lúc tắt nguồn sạc để tìm xe trong bãi rộng",
            checked = prefs.autoParkingPinEnabled
        ) {
            prefs.autoParkingPinEnabled = it
        }

        val savedPark = prefs.getParkingLocation()
        val parkSub = if (savedPark != null) {
            val fmt = SimpleDateFormat("HH:mm dd/MM", Locale.getDefault())
            "Đã lưu lúc ${fmt.format(Date(savedPark.third))} — Chạm để mở Google Maps tìm xe"
        } else {
            "Chưa có vị trí đỗ xe nào được lưu"
        }
        addActionRow(
            title = "Tìm xe đã đỗ trên Google Maps",
            subtitle = parkSub
        ) {
            if (savedPark != null) {
                DrivingToolsHelper.openParkingNavigation(this, savedPark.first, savedPark.second)
            } else {
                Toast.makeText(this, "Chưa có vị trí đỗ xe nào được lưu", Toast.LENGTH_SHORT).show()
            }
        }

        addSwitchRow(
            title = "Giữ màn hình luôn sáng khi mở HoBang",
            subtitle = "Tránh tắt màn hình khi đang xem bản đồ dẫn đường",
            checked = prefs.keepScreenOn
        ) {
            prefs.keepScreenOn = it
        }

        addSwitchRow(
            title = "Toàn màn hình tuyệt đối (Immersive Mode)",
            subtitle = "Ẩn thanh trạng thái & 3 phím điều hướng Android để tránh bấm nhầm khi lái xe",
            checked = prefs.immersiveFullscreen
        ) {
            prefs.immersiveFullscreen = it
        }

        addSwitchRow(
            title = "Khóa xoay ngang cố định (Landscape)",
            subtitle = "Luôn giữ màn hình nằm ngang phù hợp taplo ô tô",
            checked = prefs.forceLandscape
        ) {
            prefs.forceLandscape = it
        }

        addSwitchRow(
            title = "Rung nhẹ phản hồi khi chạm nút (Haptic)",
            subtitle = "Rung khẽ 1 nhịp để biết đã bấm trúng nút mà không cần rời mắt khỏi đường",
            checked = prefs.hapticFeedbackEnabled
        ) {
            prefs.hapticFeedbackEnabled = it
        }

        addSwitchRow(
            title = "Hiệu ứng chuyển cảnh & nhấn nút lò xo mượt",
            subtitle = "Tự động tắt ở chế độ Máy Yếu (LITE) để đảm bảo mượt tối đa",
            checked = prefs.animationsEnabled
        ) {
            prefs.animationsEnabled = it
        }

        addSectionHeader("Tự động hóa & Bảo vệ máy trên xe")
        addActionRow(
            title = "Đặt HoBang làm Màn hình chính của xe (Car Launcher)",
            subtitle = "Bấm nút Home trên màn hình Android ô tô sẽ quay thẳng về HoBang"
        ) {
            try {
                startActivity(Intent(Settings.ACTION_HOME_SETTINGS))
            } catch (_: Exception) {
                Toast.makeText(this, "Vào Cài đặt Android -> Ứng dụng mặc định -> Ứng dụng màn hình chính -> Chọn HoBang", Toast.LENGTH_LONG).show()
            }
        }

        addSwitchRow(
            title = "Tự mở sẵn các ứng dụng ngay sau màn hình chào HoBang",
            subtitle = "Vừa vào HoBang là tự khởi chạy ngay các app trong ô chia màn hình",
            checked = prefs.autoLaunchAppsOnStart
        ) {
            prefs.autoLaunchAppsOnStart = it
        }

        addSwitchRow(
            title = "Bảo vệ chống quá nhiệt taplo (> 43°C)",
            subtitle = "Hiển thị % pin & nhiệt độ trên Dock, tự giảm sáng khi phơi nắng quá nóng",
            checked = prefs.thermalGuardEnabled
        ) {
            prefs.thermalGuardEnabled = it
        }
        addSwitchRow(
            title = "Tự mở HoBang khi bật khóa điện / kết nối Bluetooth",
            subtitle = "Vừa nổ máy xe sẽ tự hiện màn hình chào HoBang rồi vào giao diện chia ô",
            checked = prefs.autoStartOnCarPower
        ) {
            prefs.autoStartOnCarPower = it
        }

        addSwitchRow(
            title = "Ngủ sâu tiết kiệm pin khi tắt máy xe (Deep Sleep)",
            subtitle = "Rút nguồn sạc sẽ hạ sáng tối đa, tắt GPS và tạm dừng app để không tụt pin qua đêm",
            checked = prefs.deepSleepOnPowerOff
        ) {
            prefs.deepSleepOnPowerOff = it
        }

        addSectionHeader("Đa nhiệm Freeform & Nút nổi")
        addSwitchRow(
            title = "Mở app vào đúng tọa độ ô (Freeform / Split-Screen)",
            subtitle = "Tự đặt khung kích thước cho ứng dụng khi mở trên màn Android hoặc máy bật Freeform",
            checked = prefs.useFreeformBounds
        ) {
            prefs.useFreeformBounds = it
        }

        addSwitchRow(
            title = "Hiện nút nổi \"HB\" trên màn hình",
            subtitle = "Chạm nút tròn HB để quay lại HoBang từ bất kỳ ứng dụng nào",
            checked = prefs.floatingDockEnabled
        ) { enabled ->
            if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                prefs.floatingDockEnabled = true
                Toast.makeText(this, "Hãy cấp quyền 'Hiển thị trên ứng dụng khác' cho HoBang", Toast.LENGTH_LONG).show()
                startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
            } else {
                prefs.floatingDockEnabled = enabled
            }
        }

        addActionRow(
            title = "Mở Tùy chọn nhà phát triển (Bật Freeform)",
            subtitle = "Bật 'Enable freeform windows' để mở nhiều app nổi cùng lúc trên màn hình"
        ) {
            try {
                startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
            } catch (_: Exception) {
                Toast.makeText(this, "Vào Cài đặt điện thoại -> Giới thiệu -> chạm 7 lần Số bản dựng trước", Toast.LENGTH_LONG).show()
            }
        }

        addSectionHeader("Tối ưu cho máy cấu hình yếu (Siêu nhẹ)")
        addActionRow(
            title = "Chế độ tiết kiệm RAM",
            subtitle = prefs.lowRamSetting.label
        ) {
            val opts = LowRamSetting.values()
            val names = opts.map { it.label }.toTypedArray()
            AlertDialog.Builder(this)
                .setTitle("Chế độ tiết kiệm RAM")
                .setItems(names) { _, which ->
                    prefs.lowRamSetting = opts[which]
                    rebuildScreen()
                }
                .show()
        }

        addActionRow(
            title = "Số ô tối đa cho phép",
            subtitle = "${prefs.maxActivePanes} ô (Thực tế đang áp dụng: ${prefs.effectiveMaxPanes} ô)"
        ) {
            val labels = arrayOf("1 ô (Nhẹ nhất)", "2 ô (Khuyên dùng máy yếu)", "3 ô", "4 ô (2x2)")
            AlertDialog.Builder(this)
                .setTitle("Số ô tối đa")
                .setItems(labels) { _, which ->
                    prefs.maxActivePanes = which + 1
                    rebuildScreen()
                }
                .show()
        }

        addSwitchRow(
            title = "Tự hồi phục thông minh (Watchdog chống đứng máy)",
            subtitle = "Khi RAM xuống mức nguy hiểm sẽ tự xả bộ nhớ và giữ nguyên ô Bản đồ (Ô 1)",
            checked = prefs.antiFreezeWatchdog
        ) {
            prefs.antiFreezeWatchdog = it
        }

        addSectionHeader("Sao lưu & Khôi phục cấu hình")
        addActionRow(
            title = "Xuất cấu hình HoBang (Sao chép JSON)",
            subtitle = "Lưu toàn bộ danh sách app, kiểu chia và 3 bộ kịch bản để dùng khi đổi máy"
        ) {
            val json = prefs.exportToJson()
            val cb = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            cb?.setPrimaryClip(ClipData.newPlainText("HoBang_Backup", json))
            Toast.makeText(this, "Đã sao chép cấu hình HoBang (JSON) vào bộ nhớ tạm!", Toast.LENGTH_LONG).show()
        }

        addActionRow(
            title = "Khôi phục cấu hình từ JSON",
            subtitle = "Dán mã JSON đã sao lưu trước đó để áp dụng lại ngay lập tức"
        ) {
            val input = EditText(this).apply {
                hint = "Dán nội dung JSON cấu hình HoBang tại đây..."
                setTextColor(palette.textPrimary)
                setHintTextColor(palette.textSecondary)
                minLines = 4
            }
            AlertDialog.Builder(this)
                .setTitle("Khôi phục cấu hình HoBang")
                .setView(input)
                .setPositiveButton("Khôi phục") { _, _ ->
                    val ok = prefs.importFromJson(input.text.toString())
                    Toast.makeText(
                        this,
                        if (ok) "Đã khôi phục cấu hình HoBang thành công!" else "Dữ liệu JSON không hợp lệ!",
                        Toast.LENGTH_LONG
                    ).show()
                    if (ok) rebuildScreen()
                }
                .setNegativeButton("Hủy", null)
                .show()
        }

        addSectionHeader("Cập nhật liên tục từ GitHub (OTA)")
        addActionRow(
            title = "Kiểm tra bản cập nhật mới nhất",
            subtitle = "Phiên bản hiện tại: v${UpdateChecker.getCurrentVersionName(this)} — Tự kiểm tra & tải APK mới từ GitHub"
        ) {
            Toast.makeText(this, "Đang kiểm tra bản cập nhật từ GitHub...", Toast.LENGTH_SHORT).show()
            UpdateChecker.checkNow(this, showUpToDateToast = true)
        }
        addActionRow(
            title = "Mở trang tải HoBang (GitHub Releases)",
            subtitle = "Xem & tải bản HoBang.apk / .deb mới nhất trên GitHub"
        ) {
            UpdateChecker.openUrl(this, UpdateChecker.RELEASES_PAGE_URL)
        }

        scroll.addView(contentCol)
        setContentView(scroll)
    }

    private fun addSectionHeader(title: String) {
        val tv = TextView(this).apply {
            text = title.uppercase()
            setTextColor(palette.accent)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(12)
                bottomMargin = dp(6)
            }
        }
        contentCol.addView(tv)
    }

    private fun makeRowCard(): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(palette.surface)
                cornerRadius = dp(10).toFloat()
                setStroke(dp(1), palette.border)
            }
            setPadding(dp(14), dp(12), dp(14), dp(12))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(8) }
        }
    }

    private fun addActionRow(title: String, subtitle: String, onClick: () -> Unit) {
        val row = makeRowCard()
        val textCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        textCol.addView(TextView(this).apply {
            text = title
            setTextColor(palette.textPrimary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            typeface = Typeface.DEFAULT_BOLD
        })
        textCol.addView(TextView(this).apply {
            text = subtitle
            setTextColor(palette.textSecondary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(3) }
        })
        row.addView(textCol)
        row.addView(TextView(this).apply {
            text = "›"
            setTextColor(palette.textSecondary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            setPadding(dp(8), 0, 0, 0)
        })
        row.setOnClickListener { onClick() }
        contentCol.addView(row)
    }

    private fun addSwitchRow(title: String, subtitle: String, checked: Boolean, onChange: (Boolean) -> Unit) {
        val row = makeRowCard()
        val textCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        textCol.addView(TextView(this).apply {
            text = title
            setTextColor(palette.textPrimary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            typeface = Typeface.DEFAULT_BOLD
        })
        textCol.addView(TextView(this).apply {
            text = subtitle
            setTextColor(palette.textSecondary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(3) }
        })
        val sw = Switch(this).apply {
            isChecked = checked
            setOnCheckedChangeListener { _, isChecked -> onChange(isChecked) }
        }
        row.addView(textCol)
        row.addView(sw)
        row.setOnClickListener { sw.isChecked = !sw.isChecked }
        contentCol.addView(row)
    }
}
