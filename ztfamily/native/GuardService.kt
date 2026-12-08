package __PKG__

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import org.json.JSONObject
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Runs on the child's phone.
 * - Filter mode: every DNS query goes through CleanBrowsing "Family" (blocks adult sites,
 *   forces Safe Search on Google / YouTube).
 * - Block mode: all Internet traffic is dropped (bedtime, daily limit reached, or parent's order).
 * Rules come from the parent's phone through Supabase every 30 seconds.
 */
class GuardService : VpnService() {

    companion object {
        const val SUPA_URL = "https://jydjaztpyieaaunzmftk.supabase.co"
        const val SUPA_KEY = "sb_publishable_pSz_ApDvvtrY5JbuAPFvlA_ZNjaEkf-"
        const val ACTION_STOP = "zt.family.STOP"
        const val ACTION_SYNC = "zt.family.SYNC"
        private const val FAKE_DNS = "10.111.0.1"
        private val FAMILY_DNS = arrayOf("185.228.168.168", "185.228.169.168")
        private const val CHANNEL = "zt_guard"
        private const val TICK_MS = 15_000L

        fun prefs(ctx: Context): SharedPreferences =
            ctx.getSharedPreferences("zt_guard", Context.MODE_PRIVATE)

        fun start(ctx: Context) {
            val i = Intent(ctx, GuardService::class.java)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun sendAction(ctx: Context, action: String) {
            val i = Intent(ctx, GuardService::class.java).setAction(action)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun tr(ctx: Context, ar: String, fr: String): String =
            if (prefs(ctx).getString("lang", "ar") == "fr") fr else ar

        private val REASONS_FR = mapOf(
            "الوالدين قطعو الأنترنيت" to "les parents ont coupé Internet",
            "تبدلات إعدادات DNS فالتليفون" to "réglages DNS modifiés",
            "وقت النعاس" to "heure du coucher",
            "سالا الوقت ديال اليوم" to "temps du jour écoulé",
        )

        fun adminActive(ctx: Context): Boolean {
            val dpm = ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
            return dpm.isAdminActive(ComponentName(ctx, AdminReceiver::class.java))
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val netPool = Executors.newSingleThreadExecutor()
    private val dnsPool = Executors.newFixedThreadPool(4)
    private lateinit var p: SharedPreferences

    @Volatile private var tun: ParcelFileDescriptor? = null
    @Volatile private var tunOut: FileOutputStream? = null
    private var mode = -1 // -1 none, 0 filter, 1 block
    private var looping = false
    private var tickCount = 0
    private var lastTick = 0L
    private var revoked = false

    override fun onCreate() {
        super.onCreate()
        p = prefs(this)
        goForeground(tr(this, "الحماية خدامة", "Protection active"))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        goForeground(statusText())
        when (intent?.action) {
            ACTION_STOP -> {
                p.edit().putBoolean("enabled", false).apply()
                looping = false
                handler.removeCallbacksAndMessages(null)
                closeTun()
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_SYNC -> {
                netPool.execute { sync() }
                updateNotification()
            }
        }
        p.edit().putBoolean("enabled", true).apply()
        revoked = false
        if (!looping) {
            looping = true
            lastTick = System.currentTimeMillis()
            handler.post(tick)
            netPool.execute { sync() }
        }
        apply()
        return START_STICKY
    }

    override fun onRevoke() {
        // The VPN was switched off from the phone settings: tell the parent.
        revoked = true
        closeTun()
        p.edit().putString("note", "الحماية تطفات من الإعدادات ديال التليفون").apply()
        netPool.execute { sync() }
        goForeground(tr(this, "⚠️ الحماية تطفات", "⚠️ Protection désactivée"))
    }

    override fun onDestroy() {
        looping = false
        handler.removeCallbacksAndMessages(null)
        closeTun()
        if (p.getBoolean("enabled", false)) {
            // Killed by the system: come back.
            handler.postDelayed({ try { start(applicationContext) } catch (_: Throwable) {} }, 2000)
        }
        super.onDestroy()
    }

    // ------------------------------------------------------------------ loop

    private val tick = object : Runnable {
        override fun run() {
            if (!looping) return
            val now = System.currentTimeMillis()
            val elapsed = (now - lastTick).coerceIn(0L, 60_000L)
            lastTick = now
            countUsage(elapsed)
            apply()
            tickCount++
            if (tickCount % 2 == 0) netPool.execute { sync() }
            handler.postDelayed(this, TICK_MS)
        }
    }

    private fun nowServer(): Long = System.currentTimeMillis() + p.getLong("offset", 0)

    private fun today(): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(nowServer()))

    private fun countUsage(elapsedMs: Long) {
        val day = today()
        if (p.getString("used_day", "") != day) {
            p.edit().putString("used_day", day).putLong("used_ms", 0).apply()
        }
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (pm.isInteractive && mode == 0) {
            p.edit().putLong("used_ms", p.getLong("used_ms", 0) + elapsedMs).apply()
        }
    }

    private fun usedMinutes(): Int = (p.getLong("used_ms", 0) / 60_000).toInt()

    /** Returns the reason the Internet must be cut, or "" if allowed. */
    private fun lockReason(): String {
        if (!p.getBoolean("paired", false)) return ""
        val now = nowServer()
        if (p.getBoolean("lock_now", false)) return "الوالدين قطعو الأنترنيت"
        if (privateDnsSet()) return "تبدلات إعدادات DNS فالتليفون"
        if (p.getLong("allow_until", 0) > now) return ""
        if (p.getBoolean("bed_enabled", false)) {
            val c = Calendar.getInstance().apply { timeInMillis = now }
            val m = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)
            val s = p.getInt("bed_start", 1320)
            val e = p.getInt("bed_end", 420)
            val inBed = when {
                s == e -> false
                s < e -> m in s until e
                else -> m >= s || m < e
            }
            if (inBed) return "وقت النعاس"
        }
        val limit = p.getInt("daily_limit", 0)
        if (limit > 0 && usedMinutes() >= limit) return "سالا الوقت ديال اليوم"
        return ""
    }

    /** A custom "Private DNS" would skip the family filter: treat it as tampering. */
    private fun privateDnsSet(): Boolean {
        if (Build.VERSION.SDK_INT < 28) return false
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val net = cm.activeNetwork ?: return false
            !cm.getLinkProperties(net)?.privateDnsServerName.isNullOrEmpty()
        } catch (_: Throwable) {
            false
        }
    }

    @Synchronized
    private fun apply() {
        if (revoked || VpnService.prepare(this) != null) {
            mode = -1
            updateNotification()
            return
        }
        val reason = lockReason()
        val want = if (reason.isEmpty()) 0 else 1
        if (want != mode || tun == null) establish(want == 1)
        p.edit().putString("reason", reason).putBoolean("locked", want == 1).apply()
        updateNotification()
    }

    // ------------------------------------------------------------------ server

    private fun sync() {
        val vpnOk = !revoked && VpnService.prepare(this) == null && tun != null
        val adminOk = adminActive(this)
        val notes = mutableListOf<String>()
        if (!vpnOk) notes.add(p.getString("note", null) ?: "الحماية (VPN) طافية")
        if (!adminOk) notes.add("صلاحية منع الحذف (المسؤول) تحيدات")
        if (privateDnsSet()) notes.add("تبدل «DNS خاص» فالإعدادات، الأنترنيت تقطع")
        val id = p.getString("child_id", null) ?: return
        val body = JSONObject()
            .put("p_id", id)
            .put("p_used", usedMinutes())
            .put("p_day", today())
            .put("p_locked", p.getBoolean("locked", false))
            .put("p_reason", p.getString("reason", "") ?: "")
            .put("p_ok", vpnOk && adminOk && !privateDnsSet())
            .put("p_note", notes.joinToString(" • "))
        val sent = System.currentTimeMillis()
        val text = rpc("fam_report", body) ?: return
        val recv = System.currentTimeMillis()
        p.edit().putLong("last_sync", recv).apply()
        if (text.isBlank() || text == "null") return
        try {
            val j = JSONObject(text)
            val e = p.edit()
            if (j.has("server_now")) e.putLong("offset", j.getLong("server_now") - (sent + recv) / 2)
            e.putBoolean("paired", j.isNull("pair_code"))
            if (!j.isNull("pair_code")) e.putString("pair_code", j.getString("pair_code"))
            e.putBoolean("lock_now", j.optBoolean("lock_now", false))
            e.putBoolean("bed_enabled", j.optBoolean("bed_enabled", false))
            e.putInt("bed_start", j.optInt("bed_start", 1320))
            e.putInt("bed_end", j.optInt("bed_end", 420))
            e.putInt("daily_limit", j.optInt("daily_limit", 0))
            e.putLong("allow_until", j.optLong("allow_until", 0))
            e.putString("pin", j.optString("pin", ""))
            e.putString("name", j.optString("name", ""))
            e.apply()
            if (vpnOk) p.edit().remove("note").apply()
        } catch (_: Throwable) {
        }
        handler.post { apply() }
    }

    private fun rpc(fn: String, body: JSONObject): String? = try {
        val c = URL("$SUPA_URL/rest/v1/rpc/$fn").openConnection() as HttpURLConnection
        c.requestMethod = "POST"
        c.connectTimeout = 15_000
        c.readTimeout = 15_000
        c.doOutput = true
        c.setRequestProperty("apikey", SUPA_KEY)
        c.setRequestProperty("Content-Type", "application/json")
        c.outputStream.use { it.write(body.toString().toByteArray()) }
        val code = c.responseCode
        val out = (if (code in 200..299) c.inputStream else c.errorStream)
            ?.bufferedReader()?.use { it.readText() }
        c.disconnect()
        if (code in 200..299) out ?: "" else null
    } catch (_: Throwable) {
        null
    }

    // ------------------------------------------------------------------ VPN

    private fun establish(block: Boolean) {
        val b = Builder()
            .setSession("ZT Family")
            .addAddress("10.111.0.2", 32)
            .addDnsServer(FAKE_DNS)
        try { b.addDisallowedApplication(packageName) } catch (_: Throwable) {}
        if (block) {
            b.addRoute("0.0.0.0", 0)
            try {
                b.addAddress("fd00:111::2", 128)
                b.addRoute("::", 0)
            } catch (_: Throwable) {}
        } else {
            b.addRoute(FAKE_DNS, 32)
        }
        if (Build.VERSION.SDK_INT >= 29) b.setMetered(false)
        b.setBlocking(true)
        val newTun = try { b.establish() } catch (_: Throwable) { null } ?: return
        val old = tun
        tun = newTun
        tunOut = FileOutputStream(newTun.fileDescriptor)
        mode = if (block) 1 else 0
        try { old?.close() } catch (_: Throwable) {}
        Thread({ readLoop(newTun, block) }, "zt-tun").start()
    }

    private fun closeTun() {
        val t = tun
        tun = null
        tunOut = null
        mode = -1
        try { t?.close() } catch (_: Throwable) {}
    }

    private fun readLoop(fd: ParcelFileDescriptor, block: Boolean) {
        val input = FileInputStream(fd.fileDescriptor)
        val buf = ByteArray(32767)
        while (tun === fd) {
            val n = try { input.read(buf) } catch (_: Throwable) { -1 }
            if (n < 0) break
            if (n == 0 || block) continue // block mode: drop everything
            val pkt = buf.copyOf(n)
            dnsPool.execute { handleDns(pkt, fd) }
        }
    }

    /** Forwards a DNS query (IPv4/UDP to FAKE_DNS:53) to the family DNS and writes back the answer. */
    private fun handleDns(pkt: ByteArray, fd: ParcelFileDescriptor) {
        if (pkt.size < 28 || (pkt[0].toInt() shr 4) != 4 || pkt[9].toInt() != 17) return
        val ihl = (pkt[0].toInt() and 0x0f) * 4
        if (pkt.size < ihl + 8) return
        val dport = ((pkt[ihl + 2].toInt() and 0xff) shl 8) or (pkt[ihl + 3].toInt() and 0xff)
        if (dport != 53) return
        val query = pkt.copyOfRange(ihl + 8, pkt.size)
        var answer: ByteArray? = null
        for (server in FAMILY_DNS) {
            answer = try {
                DatagramSocket().use { s ->
                    protect(s)
                    s.soTimeout = 4000
                    s.send(DatagramPacket(query, query.size, InetAddress.getByName(server), 53))
                    val rb = ByteArray(4096)
                    val rp = DatagramPacket(rb, rb.size)
                    s.receive(rp)
                    rb.copyOf(rp.length)
                }
            } catch (_: Throwable) { null }
            if (answer != null) break
        }
        val a = answer ?: return
        val total = 28 + a.size
        val r = ByteArray(total)
        r[0] = 0x45
        r[2] = (total shr 8).toByte(); r[3] = total.toByte()
        r[6] = 0x40
        r[8] = 64
        r[9] = 17
        System.arraycopy(pkt, 16, r, 12, 4) // src = old dst
        System.arraycopy(pkt, 12, r, 16, 4) // dst = old src
        var sum = 0
        for (i in 0 until 20 step 2) sum += ((r[i].toInt() and 0xff) shl 8) or (r[i + 1].toInt() and 0xff)
        while (sum shr 16 != 0) sum = (sum and 0xffff) + (sum shr 16)
        val cs = sum.inv() and 0xffff
        r[10] = (cs shr 8).toByte(); r[11] = cs.toByte()
        r[20] = 0; r[21] = 53
        r[22] = pkt[ihl]; r[23] = pkt[ihl + 1]
        val ulen = 8 + a.size
        r[24] = (ulen shr 8).toByte(); r[25] = ulen.toByte()
        System.arraycopy(a, 0, r, 28, a.size)
        if (tun !== fd) return
        try {
            synchronized(this) { tunOut?.write(r) }
        } catch (_: Throwable) {}
    }

    // ------------------------------------------------------------------ notification

    private fun statusText(): String {
        if (!::p.isInitialized) return "ZT Family"
        if (revoked || mode == -1) return tr(this, "⚠️ الحماية طافية", "⚠️ Protection désactivée")
        val reason = p.getString("reason", "") ?: ""
        return if (reason.isNotEmpty()) {
            tr(this, "🔒 الأنترنيت مقطوع: $reason", "🔒 Internet coupé : ${REASONS_FR[reason] ?: reason}")
        } else {
            tr(
                this,
                "✅ محمي • الاستعمال اليوم: ${usedMinutes()} دقيقة",
                "✅ Protégé • Utilisation aujourd’hui : ${usedMinutes()} min"
            )
        }
    }

    private fun buildNotification(text: String): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "ZT Family", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)
        val pi = PendingIntent.getActivity(
            this, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
        else Notification.Builder(this)
        return b.setContentTitle("ZT Family")
            .setContentText(text)
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .setContentIntent(pi)
            .build()
    }

    private fun goForeground(text: String) {
        val n = buildNotification(text)
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(1, n)
            }
        } catch (_: Throwable) {}
    }

    private fun updateNotification() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try { nm.notify(1, buildNotification(statusText())) } catch (_: Throwable) {}
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }
}
