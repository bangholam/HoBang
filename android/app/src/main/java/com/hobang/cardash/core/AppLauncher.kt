package com.hobang.cardash.core

import android.app.ActivityOptions
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.graphics.drawable.Drawable
import android.os.Build
import android.util.LruCache
import android.widget.Toast

data class InstalledApp(
    val packageName: String,
    val label: String
)

object AppLauncher {

    // Bộ đệm icon cực gọn để tiết kiệm RAM trên máy yếu (chỉ giữ tối đa 48 icon)
    private val iconCache = LruCache<String, Drawable>(48)

    fun loadInstalledApps(context: Context, onlyAllowed: Boolean, prefs: AppPrefs): List<InstalledApp> {
        val pm = context.packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveList = pm.queryIntentActivities(mainIntent, 0)
        val selfPkg = context.packageName

        val seen = HashSet<String>()
        val result = ArrayList<InstalledApp>(resolveList.size)

        for (ri in resolveList) {
            val pkg = ri.activityInfo?.packageName ?: continue
            if (pkg == selfPkg || !seen.add(pkg)) continue
            if (onlyAllowed && !prefs.isPackageAllowed(pkg)) continue
            val label = ri.loadLabel(pm)?.toString()?.takeIf { it.isNotBlank() } ?: pkg
            result.add(InstalledApp(pkg, label))
        }

        result.sortBy { it.label.lowercase() }
        return result
    }

    fun getAppLabel(context: Context, packageName: String): String {
        return try {
            val pm = context.packageManager
            val appInfo = pm.getApplicationInfo(packageName, 0)
            pm.getApplicationLabel(appInfo).toString()
        } catch (_: Exception) {
            packageName
        }
    }

    fun getAppIcon(context: Context, packageName: String): Drawable? {
        iconCache.get(packageName)?.let { return it }
        return try {
            val icon = context.packageManager.getApplicationIcon(packageName)
            iconCache.put(packageName, icon)
            icon
        } catch (_: Exception) {
            null
        }
    }

    fun clearIconCache() {
        iconCache.evictAll()
    }

    /**
     * Mở ứng dụng Android vào đúng khung chia màn hình:
     * - Hỗ trợ Android Freeform Multi-Window (màn hình Android ô tô, máy bật Freeform): mở đúng tọa độ Rect của ô!
     * - Tự động fallback sang Split-Screen Adjacent (FLAG_ACTIVITY_LAUNCH_ADJACENT) trên điện thoại Android 7+ thông thường.
     */
    fun launchAppInBounds(
        context: Context,
        packageName: String,
        screenBounds: Rect?,
        preferAdjacent: Boolean,
        useFreeformBounds: Boolean
    ): Boolean {
        val launchIntent = context.packageManager.getLaunchIntentForPackage(packageName)
        if (launchIntent == null) {
            Toast.makeText(context, "Không tìm thấy ứng dụng: $packageName", Toast.LENGTH_SHORT).show()
            return false
        }

        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
        if (preferAdjacent && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            launchIntent.addFlags(Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT)
        }

        return try {
            if (useFreeformBounds && screenBounds != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                val options = ActivityOptions.makeBasic()
                options.launchBounds = screenBounds
                context.startActivity(launchIntent, options.toBundle())
            } else {
                context.startActivity(launchIntent)
            }
            true
        } catch (_: Exception) {
            // Fallback an toàn không truyền bounds
            try {
                val fallbackIntent = context.packageManager.getLaunchIntentForPackage(packageName)
                    ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (fallbackIntent != null) {
                    context.startActivity(fallbackIntent)
                    true
                } else {
                    false
                }
            } catch (_: Exception) {
                false
            }
        }
    }
}
