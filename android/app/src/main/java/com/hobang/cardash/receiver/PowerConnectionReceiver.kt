package com.hobang.cardash.receiver

import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.ui.SplashActivity

/**
 * Tự động hóa dành cho máy Android để cố định trên xe:
 * - Khi bật khóa điện (cắm sạc) hoặc kết nối Bluetooth xe -> tự khởi chạy HoBang (hiện màn hình chào HoBang rồi vào).
 * - Khi tắt máy xe (mất nguồn sạc) -> gửi tín hiệu vào chế độ Ngủ Sâu (Deep Sleep) để không tụt pin qua đêm.
 */
class PowerConnectionReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val prefs = AppPrefs(context)

        when (action) {
            Intent.ACTION_POWER_CONNECTED,
            Intent.ACTION_BOOT_COMPLETED,
            BluetoothDevice.ACTION_ACL_CONNECTED -> {
                if (prefs.autoStartOnCarPower) {
                    // Đánh thức HoBang (hiện tên HoBang trước rồi vào bảng điều khiển)
                    val wakeIntent = Intent(context, SplashActivity::class.java).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    }
                    try {
                        context.startActivity(wakeIntent)
                    } catch (_: Exception) {
                    }
                    context.sendBroadcast(Intent(ACTION_EXIT_DEEP_SLEEP).setPackage(context.packageName))
                }
            }

            Intent.ACTION_POWER_DISCONNECTED -> {
                if (prefs.deepSleepOnPowerOff) {
                    context.sendBroadcast(Intent(ACTION_ENTER_DEEP_SLEEP).setPackage(context.packageName))
                }
            }
        }
    }

    companion object {
        const val ACTION_ENTER_DEEP_SLEEP = "com.hobang.cardash.ACTION_ENTER_DEEP_SLEEP"
        const val ACTION_EXIT_DEEP_SLEEP = "com.hobang.cardash.ACTION_EXIT_DEEP_SLEEP"
    }
}
