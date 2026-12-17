package com.hobang.cardash.car

import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.SectionedItemList
import androidx.car.app.model.Template
import com.hobang.cardash.core.AppLauncher
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.LayoutMode
import kotlin.math.roundToInt

/**
 * Màn hình chọn bố cục gốc trên Android Auto:
 * - Phần trên: Setup chia màn hình gần nhất (khôi phục 1 chạm).
 * - Phần dưới: 6 kiểu chia màn hình chuẩn (không trùng lặp).
 */
class HoBangCarLayoutScreen(carContext: CarContext) : Screen(carContext) {

    private val prefs = AppPrefs(carContext)

    override fun onGetTemplate(): Template {
        val maxPanes = prefs.effectiveMaxPanes
        val templateBuilder = ListTemplate.Builder()
            .setTitle("HoBang • Chia màn hình")
            .setHeaderAction(Action.BACK)

        // 1. Setup chia màn hình gần nhất
        val recents = prefs.getRecentSetups().filter { it.layoutMode.paneCount <= maxPanes }
        if (recents.isNotEmpty()) {
            val recentListBuilder = ItemList.Builder()
            for (setup in recents.take(3)) {
                val pct = (setup.primaryRatio * 100f).roundToInt()
                val ratioTag = if (setup.layoutMode.paneCount > 1) " ($pct/${100 - pct}%)" else ""
                val appsSummary = setup.panePackages.take(setup.layoutMode.paneCount)
                    .filter { it.isNotBlank() }
                    .joinToString(" + ") { AppLauncher.getAppLabel(carContext, it) }
                    .ifBlank { "Ô trống" }

                recentListBuilder.addItem(
                    Row.Builder()
                        .setTitle("${setup.layoutMode.displayName}$ratioTag")
                        .addText(appsSummary)
                        .setOnClickListener {
                            prefs.applyRecentSetup(setup)
                            CarToast.makeText(carContext, "Đã khôi phục setup gần nhất", CarToast.LENGTH_SHORT).show()
                            screenManager.pop()
                        }
                        .build()
                )
            }
            templateBuilder.addSectionedList(
                SectionedItemList.create(recentListBuilder.build(), "Setup chia màn hình gần nhất")
            )
        }

        // 2. 6 kiểu chia màn hình chuẩn
        val layoutListBuilder = ItemList.Builder()
        val allowed = LayoutMode.values().filter { it.paneCount <= maxPanes }
        for (mode in allowed) {
            val activeMark = if (mode == prefs.layoutMode) " ✓" else ""
            layoutListBuilder.addItem(
                Row.Builder()
                    .setTitle("${mode.shortLabel}  ${mode.displayName}$activeMark")
                    .setOnClickListener {
                        prefs.layoutMode = mode
                        prefs.primarySplitRatio = mode.defaultPrimaryRatio
                        prefs.recordCurrentAsRecentSetup()
                        CarToast.makeText(carContext, "Đã đổi: ${mode.displayName}", CarToast.LENGTH_SHORT).show()
                        screenManager.pop()
                    }
                    .build()
            )
        }
        templateBuilder.addSectionedList(
            SectionedItemList.create(layoutListBuilder.build(), "Chọn kiểu chia màn hình")
        )

        return templateBuilder.build()
    }
}

/**
 * Màn hình chọn ứng dụng từ điện thoại để gán vào từng ô chia màn hình ngay trên Android Auto.
 */
class HoBangCarAppListScreen(
    carContext: CarContext,
    private var targetPaneIndex: Int
) : Screen(carContext) {

    private val prefs = AppPrefs(carContext)

    override fun onGetTemplate(): Template {
        val apps = AppLauncher.loadInstalledApps(carContext, onlyAllowed = true, prefs = prefs)
        val paneCount = prefs.layoutMode.paneCount.coerceAtMost(prefs.effectiveMaxPanes)
        val listBuilder = ItemList.Builder()

        // Nút chuyển nhanh ô muốn gán (Ô 1 -> Ô 2 -> ...)
        if (paneCount > 1) {
            val nextPane = (targetPaneIndex + 1) % paneCount
            listBuilder.addItem(
                Row.Builder()
                    .setTitle("Đang chọn cho: Ô ${targetPaneIndex + 1}")
                    .addText("Chạm để chuyển sang gán cho Ô ${nextPane + 1}")
                    .setOnClickListener {
                        targetPaneIndex = nextPane
                        invalidate()
                    }
                    .build()
            )
        }

        // Android Auto giới hạn số dòng hiển thị an toàn khi lái xe (~6-12 dòng tùy xe)
        val maxItems = 10
        for (app in apps.take(maxItems)) {
            listBuilder.addItem(
                Row.Builder()
                    .setTitle(app.label)
                    .addText(app.packageName)
                    .setOnClickListener {
                        prefs.setPanePackage(targetPaneIndex, app.packageName)
                        prefs.recordCurrentAsRecentSetup()
                        CarToast.makeText(
                            carContext,
                            "Đã thêm ${app.label} vào Ô ${targetPaneIndex + 1}",
                            CarToast.LENGTH_SHORT
                        ).show()
                        screenManager.pop()
                    }
                    .build()
            )
        }

        if (apps.isEmpty()) {
            listBuilder.setNoItemsMessage("Hãy mở HoBang trên điện thoại → Cài đặt → Chọn ứng dụng trước.")
        }

        return ListTemplate.Builder()
            .setTitle("Thêm ứng dụng vào Ô ${targetPaneIndex + 1}")
            .setHeaderAction(Action.BACK)
            .setSingleList(listBuilder.build())
            .build()
    }
}
