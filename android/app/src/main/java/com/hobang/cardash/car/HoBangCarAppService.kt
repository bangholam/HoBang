package com.hobang.cardash.car

import android.content.Intent
import androidx.car.app.CarAppService
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.validation.HostValidator

/**
 * Điểm kết nối chính giữa HoBang và hệ thống Android Auto trên màn hình zin ô tô.
 */
class HoBangCarAppService : CarAppService() {

    override fun createHostValidator(): HostValidator {
        // Cho phép kết nối với mọi màn hình Android Auto & Desktop Head Unit (DHU)
        return HostValidator.ALLOW_ALL_HOSTS_VALIDATOR
    }

    override fun onCreateSession(): Session {
        return HoBangCarSession()
    }
}

class HoBangCarSession : Session() {
    override fun onCreateScreen(intent: Intent): Screen {
        return HoBangCarScreen(carContext)
    }
}
