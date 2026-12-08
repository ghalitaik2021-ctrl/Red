package __PKG__

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent

/** Device admin: the app cannot be uninstalled while this is active. */
class AdminReceiver : DeviceAdminReceiver() {
    override fun onDisableRequested(context: Context, intent: Intent): CharSequence =
        GuardService.tr(
            context,
            "إلا حيدتي هاد الصلاحية، الوالدين غادي يوصلهم إشعار.",
            "Si vous retirez cette autorisation, les parents seront prévenus."
        )

    override fun onDisabled(context: Context, intent: Intent) {
        if (GuardService.prefs(context).getBoolean("enabled", false)) {
            try { GuardService.sendAction(context, GuardService.ACTION_SYNC) } catch (_: Throwable) {}
        }
    }
}
