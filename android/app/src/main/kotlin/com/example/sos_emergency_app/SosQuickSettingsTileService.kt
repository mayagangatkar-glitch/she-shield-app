package com.example.sos_emergency_app

import android.content.Intent
import android.service.quicksettings.TileService

class SosQuickSettingsTileService : TileService() {
    override fun onClick() {
        super.onClick()

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            )
            putExtra("launch_source", "quick_settings_sos")
        }

        startActivityAndCollapse(launchIntent)
    }
}
