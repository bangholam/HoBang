package com.hobang.cardash.car

import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.constraints.ConstraintManager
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

private fun resolveCarListLimit(carContext: CarContext): Int {
    return try {
        val cm = carContext.getCarService(ConstraintManager::class.java)
        cm.getContentLimit(ConstraintManager.CONTENT_LIMIT_TYPE_LIST).coerceIn(6, 12)
    } catch (_: Exception) {
        6
    }
}

/**
 * Màn hình chọn bố cục gốc trên Android Auto:
 * - Luôn tuân thủ giới hạn dòng an toàn của xe (ConstraintManager, tối thiểu 6 dòng) để không bao giờ bị văng app!
 * - Hiển thị Setup chia màn hình gần nhất + 6 kiểu chia màn hình chuẩn.
 */
class HoBangCarLayoutScreen(carContext: CarContext) : Screen(carContext) {

    private val prefs = AppPrefs(carContext)

    override fun onGetTemplate(): Template {
        val maxPanes = prefs.effectiveMaxPanes
        val hostLimit = resolveCarListLimit(carContext)
        val templateBuilder = ListTemplate.Builder()
            .setTitle("HoBang • Chia màn hình")
            .setHeaderAction(Action.BACK)

        val allowed = LayoutMode.values().filter { it.paneCount <= maxPanes }
        val recents = prefs.getRecentSetups().filter { it.layoutMode.paneCount <= maxPanes }

        // Tính ngân sách dòng để tổng số dòng KHÔNG BAO GIỜ vượt quá hostLimit của màn hình xe
        val recentBudget = if (recents.isNotEmpty() && hostLimit > allowed.size) {
            (hostLimit - allowed.size).coerceAtMost(3)
        } else if (recents.isNotEmpty() && hostLimit == 6) {
            // Trên xe giới hạn cứng 6 dòng: giữ 1 setup gần nhất + 5 kiểu phổ biến nhất
            1
        } else {
            0
        }
        val layoutBudget = (hostLimit - recentBudget).coerceAtLeast(1)

        if (recentBudget > 0) {
            val recentListBuilder = ItemList.Builder()
            for (setup in recents.take(recentBudget)) {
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

        val layoutListBuilder = ItemList.Builder()
        for (mode in allowed.take(layoutBudget)) {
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
        val hostLimit = resolveCarListLimit(carContext)
        val listBuilder = ItemList.Builder()
        var usedRows = 0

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
            usedRows++
        }

        val appBudget = (hostLimit - usedRows).coerceAtLeast(1)
        for (app in apps.take(appBudget)) {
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
