package com.hobang.cardash.service

import android.app.Notification
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

data class NowPlayingInfo(
    val title: String,
    val artist: String,
    val packageName: String
)

object NowPlayingBus {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    var current: NowPlayingInfo? = null
        private set

    var listener: ((NowPlayingInfo?) -> Unit)? = null

    fun publish(info: NowPlayingInfo?) {
        current = info
        mainHandler.post { listener?.invoke(info) }
    }
}

/**
 * Service siêu nhẹ đọc tên bài hát đang phát từ Zing MP3, Spotify, YouTube Music...
 * Không chạy vòng lặp, chỉ cập nhật khi có bài hát mới -> tốn 0% pin.
 */
class NowPlayingListenerService : NotificationListenerService() {

    override fun onListenerConnected() {
        super.onListenerConnected()
        try {
            activeNotifications?.forEach { inspectNotification(it) }
        } catch (_: Exception) {
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn != null) inspectNotification(sbn)
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        val pkg = sbn?.packageName ?: return
        if (NowPlayingBus.current?.packageName == pkg) {
            NowPlayingBus.publish(null)
        }
    }

    private fun inspectNotification(sbn: StatusBarNotification) {
        val notif = sbn.notification ?: return
        val extras = notif.extras ?: return
        val isMedia = extras.containsKey(Notification.EXTRA_MEDIA_SESSION) ||
            notif.category == Notification.CATEGORY_TRANSPORT
        if (!isMedia) return

        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val artist = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        if (title.isNotEmpty()) {
            NowPlayingBus.publish(NowPlayingInfo(title, artist, sbn.packageName))
        }
    }
}
