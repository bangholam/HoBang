package com.hobang.cardash.core

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Bộ kiểm tra cập nhật tự động (OTA) siêu nhẹ từ GitHub Pages / GitHub Releases.
 * Không dùng thư viện ngoài, không tốn RAM, tự bỏ qua êm ái khi xe không có mạng.
 */
object UpdateChecker {

    const val VERSION_JSON_URL = "https://bangholam.github.io/HoBang/version.json"
    const val RELEASES_PAGE_URL = "https://github.com/bangholam/HoBang/releases/latest"
    const val DEFAULT_APK_URL = "https://github.com/bangholam/HoBang/releases/latest/download/HoBang.apk"

    @Volatile
    private var checkedThisSession = false

    fun getCurrentVersionCode(context: Context): Int {
        return try {
            val pi = context.packageManager.getPackageInfo(context.packageName, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pi.longVersionCode.toInt()
            } else {
                @Suppress("DEPRECATION")
                pi.versionCode
            }
        } catch (_: Exception) {
            150
        }
    }

    fun getCurrentVersionName(context: Context): String {
        return try {
            context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "1.5.0"
        } catch (_: Exception) {
            "1.5.0"
        }
    }

    /** Kiểm tra âm thầm 1 lần mỗi phiên mở app — chỉ hiện hộp thoại khi có bản mới hơn */
    fun checkSilently(activity: Activity) {
        if (checkedThisSession) return
        checkedThisSession = true
        checkNow(activity, showUpToDateToast = false)
    }

    /** Kiểm tra ngay lập tức (dùng khi bấm nút trong Cài đặt) */
    fun checkNow(activity: Activity, showUpToDateToast: Boolean = true) {
        val currentCode = getCurrentVersionCode(activity)
        val currentName = getCurrentVersionName(activity)
        val mainHandler = Handler(Looper.getMainLooper())

        Thread {
            var conn: HttpURLConnection? = null
            try {
                val url = URL("$VERSION_JSON_URL?t=${System.currentTimeMillis()}")
                conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 6000
                    readTimeout = 6000
                    setRequestProperty("Cache-Control", "no-cache")
                }
                if (conn.responseCode != 200) {
                    if (showUpToDateToast) {
                        mainHandler.post {
                            Toast.makeText(activity, "Chưa thể kết nối máy chủ cập nhật (HTTP ${conn.responseCode})", Toast.LENGTH_SHORT).show()
                        }
                    }
                    return@Thread
                }

                val body = conn.inputStream.bufferedReader().use { it.readText() }
                val json = JSONObject(body)
                val remoteCode = json.optInt("versionCode", 0)
                val remoteName = json.optString("versionName", "")
                val apkUrl = json.optString("apkUrl", DEFAULT_APK_URL).ifBlank { DEFAULT_APK_URL }
                val notes = json.optString("notes", "Bản cập nhật mới từ GitHub.")

                mainHandler.post {
                    if (activity.isFinishing || activity.isDestroyed) return@post
                    if (remoteCode > currentCode && remoteName.isNotEmpty()) {
                        showUpdateDialog(activity, currentName, remoteName, notes, apkUrl)
                    } else if (showUpToDateToast) {
                        Toast.makeText(activity, "HoBang đang ở phiên bản mới nhất (v$currentName)!", Toast.LENGTH_SHORT).show()
                    }
                }
            } catch (_: Exception) {
                if (showUpToDateToast) {
                    mainHandler.post {
                        if (!activity.isFinishing) {
                            Toast.makeText(activity, "Không có kết nối mạng để kiểm tra cập nhật", Toast.LENGTH_SHORT).show()
                        }
                    }
                }
            } finally {
                try { conn?.disconnect() } catch (_: Exception) {}
            }
        }.start()
    }

    private fun showUpdateDialog(
        activity: Activity,
        currentName: String,
        remoteName: String,
        notes: String,
        apkUrl: String
    ) {
        AlertDialog.Builder(activity)
            .setTitle("HoBang có bản cập nhật v$remoteName")
            .setMessage("Phiên bản hiện tại: v$currentName\nPhiên bản mới nhất: v$remoteName\n\nThay đổi:\n$notes\n\nBấm tải về để cài đè nâng cấp ngay (không mất cài đặt cũ).")
            .setPositiveButton("Tải & Cập nhật ngay") { _, _ ->
                openUrl(activity, apkUrl)
            }
            .setNegativeButton("Để sau", null)
            .show()
    }

    fun openUrl(context: Context, url: String) {
        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        } catch (_: Exception) {
            Toast.makeText(context, "Không thể mở trình duyệt tải cập nhật", Toast.LENGTH_SHORT).show()
        }
    }
}
