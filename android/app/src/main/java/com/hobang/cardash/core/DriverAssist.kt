package com.hobang.cardash.core

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.speech.RecognizerIntent
import android.view.KeyEvent
import android.widget.Toast
import androidx.core.content.ContextCompat
import kotlin.math.roundToInt

/**
 * Trợ lý lái xe toàn diện & siêu nhẹ cho HoBang v1.4:
 * - Điều khiển nhạc hệ thống (Prev / Play-Pause / Next)
 * - Gọi Trợ lý giọng nói 1 chạm (Google Assistant / Voice Search)
 * - Chế độ Tập trung lái xe (Không làm phiền DND 1 chạm)
 * - Đọc tốc độ GPS + Lưu & Mở dẫn đường tới Vị trí đỗ xe (Auto Parking Pin)
 */
object MediaControllerHelper {

    fun sendMediaKey(context: Context, keyCode: Int) {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        val eventTime = SystemClock.uptimeMillis()
        am.dispatchMediaKeyEvent(KeyEvent(eventTime, eventTime, KeyEvent.ACTION_DOWN, keyCode, 0))
        am.dispatchMediaKeyEvent(KeyEvent(eventTime, eventTime, KeyEvent.ACTION_UP, keyCode, 0))
    }

    fun previous(context: Context) = sendMediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
    fun playPause(context: Context) = sendMediaKey(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
    fun next(context: Context) = sendMediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT)
}

object DrivingToolsHelper {

    fun launchVoiceAssistant(context: Context) {
        val candidates = listOf(
            Intent(Intent.ACTION_VOICE_COMMAND).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            Intent(RecognizerIntent.ACTION_VOICE_SEARCH_HANDS_FREE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            Intent(RecognizerIntent.ACTION_WEB_SEARCH).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        for (intent in candidates) {
            try {
                context.startActivity(intent)
                return
            } catch (_: Exception) {
            }
        }
        Toast.makeText(context, "Thiết bị chưa cài Google Assistant / Tìm kiếm giọng nói", Toast.LENGTH_SHORT).show()
    }

    fun isDndActive(context: Context): Boolean {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        return nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL
    }

    fun toggleDrivingDnd(context: Context): Boolean {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !nm.isNotificationPolicyAccessGranted) {
            Toast.makeText(context, "Hãy cấp quyền 'Không làm phiền' cho HoBang để chặn thông báo rác khi lái xe", Toast.LENGTH_LONG).show()
            try {
                context.startActivity(
                    Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (_: Exception) {
            }
            return false
        }
        val turningOn = !isDndActive(context)
        nm.setInterruptionFilter(
            if (turningOn) NotificationManager.INTERRUPTION_FILTER_PRIORITY
            else NotificationManager.INTERRUPTION_FILTER_ALL
        )
        Toast.makeText(
            context,
            if (turningOn) "Đã bật Không làm phiền (Tập trung lái xe)" else "Đã tắt Không làm phiền",
            Toast.LENGTH_SHORT
        ).show()
        return turningOn
    }

    fun openParkingNavigation(context: Context, lat: Double, lon: Double) {
        val uri = Uri.parse("geo:$lat,$lon?q=$lat,$lon(Vị trí đỗ xe HoBang)")
        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            context.startActivity(intent)
        } catch (_: Exception) {
            Toast.makeText(context, "Không tìm thấy ứng dụng bản đồ để dẫn đường tới xe", Toast.LENGTH_SHORT).show()
        }
    }
}

class GpsSpeedTracker(
    private val context: Context,
    private val onLocationFix: (kmh: Int, lat: Double, lon: Double) -> Unit
) {
    private var locationManager: LocationManager? = null
    private var active = false

    var lastLat: Double? = null
        private set
    var lastLon: Double? = null
        private set

    private val listener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            lastLat = location.latitude
            lastLon = location.longitude
            val kmh = if (location.hasSpeed()) (location.speed * 3.6f).roundToInt().coerceAtLeast(0) else 0
            onLocationFix(kmh, location.latitude, location.longitude)
        }

        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {
            val lat = lastLat ?: 0.0
            val lon = lastLon ?: 0.0
            onLocationFix(0, lat, lon)
        }
    }

    fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    fun start() {
        if (active || !hasLocationPermission()) return
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        locationManager = lm
        try {
            val lastKnown = lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)
                ?: lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
            if (lastKnown != null) {
                lastLat = lastKnown.latitude
                lastLon = lastKnown.longitude
            }
            if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1500L, 3f, listener)
                active = true
            }
        } catch (_: SecurityException) {
            active = false
        } catch (_: Exception) {
            active = false
        }
    }

    fun stop() {
        if (!active) return
        try {
            locationManager?.removeUpdates(listener)
        } catch (_: Exception) {
        }
        active = false
    }
}
