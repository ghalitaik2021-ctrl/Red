package __PKG__

import android.Manifest
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var pendingCode = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt/guard")
            .setMethodCallHandler { call, result ->
                val p = GuardService.prefs(this)
                when (call.method) {
                    "state" -> {
                        val pm = getSystemService(POWER_SERVICE) as PowerManager
                        result.success(
                            mapOf(
                                "role" to (p.getString("role", "") ?: ""),
                                "childId" to (p.getString("child_id", "") ?: ""),
                                "pairCode" to (p.getString("pair_code", "") ?: ""),
                                "paired" to p.getBoolean("paired", false),
                                "enabled" to p.getBoolean("enabled", false),
                                "locked" to p.getBoolean("locked", false),
                                "reason" to (p.getString("reason", "") ?: ""),
                                "usedMin" to (p.getLong("used_ms", 0) / 60_000).toInt(),
                                "dailyLimit" to p.getInt("daily_limit", 0),
                                "lastSync" to p.getLong("last_sync", 0),
                                "pin" to (p.getString("pin", "") ?: ""),
                                "vpnOk" to (VpnService.prepare(this) == null),
                                "adminOk" to GuardService.adminActive(this),
                                "batteryOk" to (Build.VERSION.SDK_INT < 23 ||
                                    pm.isIgnoringBatteryOptimizations(packageName)),
                                "notifOk" to (Build.VERSION.SDK_INT < 33 ||
                                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                                    android.content.pm.PackageManager.PERMISSION_GRANTED),
                            )
                        )
                    }
                    "setLang" -> {
                        p.edit().putString("lang", call.argument<String>("lang") ?: "ar").apply()
                        if (p.getBoolean("enabled", false)) GuardService.sendAction(this, GuardService.ACTION_SYNC)
                        result.success(true)
                    }
                    "setRole" -> {
                        p.edit().putString("role", call.argument<String>("role") ?: "").apply()
                        result.success(true)
                    }
                    "saveChild" -> {
                        p.edit()
                            .putString("role", "child")
                            .putString("child_id", call.argument<String>("id"))
                            .putString("pair_code", call.argument<String>("code"))
                            .putBoolean("paired", false)
                            .apply()
                        result.success(true)
                    }
                    "requestVpn" -> {
                        val i = VpnService.prepare(this)
                        if (i == null) result.success(true) else launch(i, 1, result)
                    }
                    "requestAdmin" -> {
                        if (GuardService.adminActive(this)) {
                            result.success(true)
                        } else {
                            val i = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                                .putExtra(
                                    DevicePolicyManager.EXTRA_DEVICE_ADMIN,
                                    ComponentName(this, AdminReceiver::class.java)
                                )
                                .putExtra(
                                    DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                                    GuardService.tr(
                                        this,
                                        "باش ما يقدرش الولد يمسح التطبيق بلا علم الوالدين.",
                                        "Pour que l’enfant ne puisse pas supprimer l’application sans les parents."
                                    )
                                )
                            launch(i, 2, result)
                        }
                    }
                    "requestNotif" -> {
                        if (Build.VERSION.SDK_INT >= 33) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 3)
                        }
                        result.success(true)
                    }
                    "requestBattery" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 23) {
                                startActivity(
                                    Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                        .setData(Uri.parse("package:$packageName"))
                                )
                            }
                        } catch (_: Throwable) {}
                        result.success(true)
                    }
                    "openVpnSettings" -> {
                        try { startActivity(Intent(Settings.ACTION_VPN_SETTINGS)) } catch (_: Throwable) {}
                        result.success(true)
                    }
                    "start" -> {
                        GuardService.start(this)
                        result.success(true)
                    }
                    "sync" -> {
                        if (p.getBoolean("enabled", false)) {
                            GuardService.sendAction(this, GuardService.ACTION_SYNC)
                        }
                        result.success(true)
                    }
                    "stop" -> {
                        GuardService.sendAction(this, GuardService.ACTION_STOP)
                        result.success(true)
                    }
                    "removeAdmin" -> {
                        try {
                            val dpm = getSystemService(DEVICE_POLICY_SERVICE) as DevicePolicyManager
                            dpm.removeActiveAdmin(ComponentName(this, AdminReceiver::class.java))
                        } catch (_: Throwable) {}
                        result.success(true)
                    }
                    "reset" -> {
                        p.edit().clear().apply()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launch(i: Intent, code: Int, result: MethodChannel.Result) {
        pending?.success(false)
        pending = result
        pendingCode = code
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(i, code)
        } catch (_: Throwable) {
            pending = null
            result.success(false)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val r = pending ?: return
        if (requestCode != pendingCode) return
        pending = null
        r.success(resultCode == RESULT_OK)
    }
}
