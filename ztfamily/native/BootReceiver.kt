package __PKG__

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Restarts the protection after the phone reboots or the app is updated. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val p = GuardService.prefs(context)
        if (p.getString("role", "") == "child" && p.getBoolean("enabled", false)) {
            try { GuardService.start(context) } catch (_: Throwable) {}
        }
    }
}
