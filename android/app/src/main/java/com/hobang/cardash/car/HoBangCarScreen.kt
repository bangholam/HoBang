package com.hobang.cardash.car

import android.content.Context
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import androidx.car.app.AppManager
import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.SurfaceCallback
import androidx.car.app.SurfaceContainer
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.Template
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.hobang.cardash.core.AppLauncher
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.GpsSpeedTracker
import com.hobang.cardash.core.MediaControllerHelper
import com.hobang.cardash.service.NowPlayingBus

/**
 * Màn hình Android Auto chính của HoBang:
 * - Gắn SurfaceCallback với AppManager để chiếu HoBangCarPresentation trực tiếp lên màn hình zin của xe.
 * - Nhận cảm ứng onClick / onScroll từ màn hình cảm ứng của xe.
 * - Cung cấp thanh ActionStrip gốc của Android Auto để điều khiển mượt cả trên xe dùng núm xoay!
 */
class HoBangCarScreen(carContext: CarContext) : Screen(carContext), DefaultLifecycleObserver {

    private val prefs = AppPrefs(carContext)
    private var virtualDisplay: VirtualDisplay? = null
    private var presentation: HoBangCarPresentation? = null
    private var surfaceWidth = 800
    private var surfaceHeight = 480
    private var gpsTracker: GpsSpeedTracker? = null

    private val surfaceCallback = object : SurfaceCallback {

        override fun onSurfaceAvailable(surfaceContainer: SurfaceContainer) {
            releasePresentation()

            val surface = surfaceContainer.surface ?: return
            if (!surface.isValid) return
            surfaceWidth = surfaceContainer.width.coerceAtLeast(320)
            surfaceHeight = surfaceContainer.height.coerceAtLeast(200)
            val dpi = surfaceContainer.dpi.coerceIn(120, 480)

            val dm = carContext.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager ?: return
            try {
                val vd = dm.createVirtualDisplay(
                    "HoBangCarDisplay",
                    surfaceWidth,
                    surfaceHeight,
                    dpi,
                    surface,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
                )
                virtualDisplay = vd

                val pres = HoBangCarPresentation(
                    outerContext = carContext,
                    display = vd.display,
                    prefs = prefs
                ) { paneIndex, packageName ->
                    if (packageName.isNullOrBlank()) {
                        screenManager.push(HoBangCarAppListScreen(carContext, paneIndex))
                    } else {
                        val ok = AppLauncher.launchAppInBounds(
                            context = carContext,
                            packageName = packageName,
                            screenBounds = null,
                            preferAdjacent = (paneIndex > 0),
                            useFreeformBounds = prefs.useFreeformBounds
                        )
                        if (ok) {
                            val name = AppLauncher.getAppLabel(carContext, packageName)
                            CarToast.makeText(carContext, "Đang mở: $name", CarToast.LENGTH_SHORT).show()
                        }
                    }
                }
                pres.show()
                pres.updateNowPlaying(NowPlayingBus.current)
                presentation = pres
            } catch (_: Exception) {
                releasePresentation()
                CarToast.makeText(
                    carContext,
                    "HoBang: Dùng thanh nút trên để chọn app & chia màn hình",
                    CarToast.LENGTH_SHORT
                ).show()
            }
        }

        override fun onVisibleAreaChanged(visibleArea: Rect) {
            presentation?.updateVisibleArea(visibleArea, surfaceWidth, surfaceHeight)
        }

        override fun onSurfaceDestroyed(surfaceContainer: SurfaceContainer) {
            releasePresentation()
        }

        override fun onClick(x: Float, y: Float) {
            presentation?.handleSurfaceClick(x, y)
        }

        override fun onScroll(distanceX: Float, distanceY: Float) {
            presentation?.handleSurfaceScroll(distanceX, distanceY)
        }
    }

    init {
        lifecycle.addObserver(this)
        carContext.getCarService(AppManager::class.java).setSurfaceCallback(surfaceCallback)

        gpsTracker = GpsSpeedTracker(carContext) { kmh, _, _ ->
            presentation?.updateSpeed(kmh)
        }
    }

    override fun onResume(owner: LifecycleOwner) {
        if (prefs.showGpsSpeed) gpsTracker?.start()
        NowPlayingBus.listener = { info -> presentation?.updateNowPlaying(info) }
        presentation?.updateNowPlaying(NowPlayingBus.current)
        presentation?.refreshUi()
        invalidate()
    }

    override fun onPause(owner: LifecycleOwner) {
        gpsTracker?.stop()
        NowPlayingBus.listener = null
    }

    override fun onDestroy(owner: LifecycleOwner) {
        gpsTracker?.stop()
        NowPlayingBus.listener = null
        try {
            carContext.getCarService(AppManager::class.java).setSurfaceCallback(null)
        } catch (_: Exception) {
        }
        releasePresentation()
    }

    private fun releasePresentation() {
        try { presentation?.dismiss() } catch (_: Exception) {}
        presentation = null
        try { virtualDisplay?.release() } catch (_: Exception) {}
        virtualDisplay = null
    }

    override fun onGetTemplate(): Template {
        val actionStrip = ActionStrip.Builder()
            .addAction(
                Action.Builder()
                    .setTitle("Chia ô")
                    .setOnClickListener {
                        screenManager.push(HoBangCarLayoutScreen(carContext))
                    }
                    .build()
            )
            .addAction(
                Action.Builder()
                    .setTitle("Chọn App")
                    .setOnClickListener {
                        screenManager.push(HoBangCarAppListScreen(carContext, targetPaneIndex = 0))
                    }
                    .build()
            )
            .addAction(
                Action.Builder()
                    .setTitle("⏯ Nhạc")
                    .setOnClickListener {
                        MediaControllerHelper.playPause(carContext)
                        CarToast.makeText(carContext, "Phát / Tạm dừng nhạc", CarToast.LENGTH_SHORT).show()
                    }
                    .build()
            )
            .addAction(
                Action.Builder()
                    .setTitle("⏭")
                    .setOnClickListener {
                        MediaControllerHelper.next(carContext)
                        CarToast.makeText(carContext, "Bài tiếp theo", CarToast.LENGTH_SHORT).show()
                    }
                    .build()
            )
            .build()

        return NavigationTemplate.Builder()
            .setActionStrip(actionStrip)
            .build()
    }
}
