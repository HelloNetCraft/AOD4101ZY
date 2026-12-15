package com.odu.phone.ui

import android.Manifest
import android.app.AlertDialog
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.view.View
import android.widget.GridLayout
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import com.odu.phone.R
import com.odu.phone.data.OduStorage
import com.odu.phone.databinding.ActivityMainBinding
import com.odu.phone.net.OduApiClient
import com.odu.phone.sip.SipForegroundService
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

class MainActivity : AppCompatActivity() {
    private lateinit var binding: ActivityMainBinding
    private lateinit var storage: OduStorage
    private val api = OduApiClient()
    private var sipService: SipForegroundService? = null
    private var stateJob: Job? = null

    private val permLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { }

    private val conn = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            val svc = (service as SipForegroundService.LocalBinder).getService()
            sipService = svc
            observeService(svc)
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            sipService = null
            stateJob?.cancel()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        storage = OduStorage(this)
        binding = ActivityMainBinding.inflate(layoutInflater)
        setContentView(binding.root)

        styleShapes()
        requestRuntimePermissions()
        setupDtmfPad()
        setupCallButtons()

        val svcIntent = Intent(this, SipForegroundService::class.java)
        ContextCompat.startForegroundService(this, svcIntent)
        bindService(svcIntent, conn, Context.BIND_AUTO_CREATE)

        binding.tvRegStatus.setOnClickListener {
            binding.bottomNav.selectedItemId = R.id.nav_settings
        }

        binding.bottomNav.setOnItemSelectedListener { item ->
            val frag: Fragment = when (item.itemId) {
                R.id.nav_history -> HistoryFragment()
                R.id.nav_contacts -> ContactsFragment()
                R.id.nav_dialer -> DialerFragment()
                R.id.nav_sms -> SmsFragment()
                R.id.nav_settings -> SettingsFragment()
                else -> DialerFragment()
            }
            supportFragmentManager.beginTransaction().replace(R.id.fragmentContainer, frag).commit()
            true
        }

        val initialTab = if (intent?.getStringExtra("open_tab") == "sms") R.id.nav_sms else R.id.nav_dialer
        binding.bottomNav.selectedItemId = initialTab
    }

    private fun styleShapes() {
        val pillBg = GradientDrawable().apply {
            cornerRadius = 999f
            setColor(ContextCompat.getColor(this@MainActivity, R.color.odu_surface_tonal))
        }
        binding.tvRegStatus.background = pillBg

        val avatarBg = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(ContextCompat.getColor(this@MainActivity, R.color.odu_primary))
        }
        binding.tvCallAvatar.background = avatarBg

        val routeBg = GradientDrawable().apply {
            cornerRadius = 999f
            setColor(Color.parseColor("#1E293B"))
        }
        binding.tvCallRouteBadge.background = routeBg
    }

    fun getService(): SipForegroundService? = sipService

    fun openSettingsTab() {
        binding.bottomNav.selectedItemId = R.id.nav_settings
    }

    fun openSmsForPeer(peer: String) {
        binding.bottomNav.selectedItemId = R.id.nav_sms
        supportFragmentManager.beginTransaction()
            .replace(R.id.fragmentContainer, SmsFragment.newInstance(peer))
            .commit()
    }

    fun placeCall(rawNumber: String) {
        val target = rawNumber.trim()
        if (target.isEmpty()) return

        val isLocalSip = target.matches(Regex("^100[1-3]$")) || target == "600" || target == "601" || target.startsWith("sip:", true)
        if (isLocalSip) {
            val st = sipService?.engine?.state?.value
            if (st == null || !st.regOk) {
                AlertDialog.Builder(this)
                    .setTitle("ODU SIP Offline")
                    .setMessage("Your phone is not registered to the ODU SIP server (${storage.loadConfig().host}:${storage.loadConfig().sipPort}).\n\nCheck Wi-Fi connection to the ODU network and verify SIP credentials in Settings.")
                    .setPositiveButton("Open Settings") { _, _ -> openSettingsTab() }
                    .setNegativeButton("Cancel", null)
                    .show()
                return
            }
            sipService?.engine?.makeCall(target)
            return
        }

        // Public PSTN / mobile number dialed: verify live ODU cellular gateway capability cleanly (no fake calls)
        val cfg = storage.loadConfig()
        val cached = sipService?.voipStatus?.value
        if (cached?.cellularVoiceSupported == true) {
            sipService?.engine?.makeCall(target)
            return
        }

        lifecycleScope.launch {
            val (allowed, msg) = if (cfg.apiToken.isNotBlank()) {
                api.checkDialRoute(cfg, target)
            } else {
                false to "This Zyxel NR7002 / AOD4101ZYR ODU has no ALSA/PCM audio codec path (+CAVIMS: 0, unbound mt6880-afe-pcm). Configure API Token in Settings to inspect live gateway state."
            }
            if (allowed) {
                sipService?.engine?.makeCall(target)
            } else {
                AlertDialog.Builder(this@MainActivity)
                    .setTitle("Cellular Calling Unsupported on Hardware")
                    .setMessage(
                        "Cannot place cellular SIM call to $target.\n\n" +
                            "Verified Hardware/Firmware Blocker:\n$msg\n\n" +
                            "What works right now:\n" +
                            "• Local LAN VoIP calls: 1001, 1002, 1003\n" +
                            "• RTP Audio Tests: 600 (Echo), 601 (1kHz Tone)\n" +
                            "• Real Cellular SIM SMS: SMS tab"
                    )
                    .setPositiveButton("OK", null)
                    .setNeutralButton("Dial Echo 600") { _, _ -> placeCall("600") }
                    .show()
            }
        }
    }

    private fun observeService(svc: SipForegroundService) {
        stateJob?.cancel()
        stateJob = lifecycleScope.launch {
            svc.engine.state.collectLatest { st ->
                val bg = binding.tvRegStatus.background as? GradientDrawable
                binding.tvRegStatus.text = st.regLabel
                if (st.regOk) {
                    bg?.setColor(Color.parseColor("#146C2E"))
                    binding.tvRegStatus.setTextColor(Color.WHITE)
                } else {
                    bg?.setColor(Color.parseColor("#B3261E"))
                    binding.tvRegStatus.setTextColor(Color.WHITE)
                }

                if (st.lastCallError.isNotEmpty() && st.callState == "IDLE") {
                    val err = st.lastCallError
                    svc.engine.clearLastError()
                    AlertDialog.Builder(this@MainActivity)
                        .setTitle("Call Ended")
                        .setMessage("SIP reason: $err")
                        .setPositiveButton("OK", null)
                        .show()
                }

                if (st.callState == "IDLE") {
                    binding.callPanel.visibility = View.GONE
                    binding.dtmfPad.visibility = View.GONE
                } else {
                    binding.callPanel.visibility = View.VISIBLE
                    val mm = st.callSeconds / 60
                    val ss = st.callSeconds % 60
                    val dur = String.format("%02d:%02d", mm, ss)
                    binding.tvCallState.text = when (st.callState) {
                        "CONNECTED" -> dur
                        "PAUSED" -> "ON HOLD · $dur"
                        "DIALING" -> "Calling via ODU LAN..."
                        "RINGING" -> "Ringing..."
                        "INCOMING" -> "Incoming ODU VoIP Call"
                        else -> st.callState
                    }
                    val dispName = st.peerName.ifEmpty { st.peerNumber }
                    binding.tvCallPeer.text = dispName
                    binding.tvCallSubNumber.text = if (st.peerName != st.peerNumber) st.peerNumber else "Local SIP Extension"
                    binding.tvCallAvatar.text = dispName.take(2).uppercase()

                    val isIncoming = (st.callState == "INCOMING")
                    binding.btnCallAnswer.visibility = if (isIncoming) View.VISIBLE else View.GONE
                    binding.callControlsGrid.visibility = if (isIncoming) View.INVISIBLE else View.VISIBLE
                    binding.btnCallEnd.text = if (isIncoming) "Decline" else "End Call"

                    styleToggleButton(binding.btnCallMute, st.isMuted, "Muted", "Mute")
                    styleToggleButton(binding.btnCallSpeaker, st.isSpeaker, "Speaker On", "Speaker")
                    styleToggleButton(binding.btnCallHold, st.isHeld, "Resume", "Hold")
                    styleToggleButton(binding.btnCallBt, st.isBluetooth, "BT Active", "Bluetooth")
                    binding.btnCallBt.isEnabled = st.hasBluetooth || st.isBluetooth
                    binding.btnCallBt.alpha = if (binding.btnCallBt.isEnabled) 1.0f else 0.45f
                }
            }
        }
    }

    private fun styleToggleButton(btn: MaterialButton, active: Boolean, onTxt: String, offTxt: String) {
        btn.text = if (active) onTxt else offTxt
        btn.backgroundTintList = ColorStateList.valueOf(
            if (active) Color.parseColor("#D3E3FD") else Color.parseColor("#1E293B")
        )
        btn.setTextColor(if (active) Color.parseColor("#041E49") else Color.WHITE)
    }

    private fun setupCallButtons() {
        binding.btnCallAnswer.setOnClickListener { sipService?.engine?.answer() }
        binding.btnCallEnd.setOnClickListener { sipService?.engine?.hangupOrReject() }
        binding.btnCallMute.setOnClickListener { sipService?.engine?.toggleMute() }
        binding.btnCallSpeaker.setOnClickListener { sipService?.engine?.toggleSpeaker() }
        binding.btnCallHold.setOnClickListener { sipService?.engine?.toggleHold() }
        binding.btnCallBt.setOnClickListener { sipService?.engine?.toggleBluetooth() }
        binding.btnCallDtmf.setOnClickListener {
            val open = binding.dtmfPad.visibility != View.VISIBLE
            binding.dtmfPad.visibility = if (open) View.VISIBLE else View.GONE
            styleToggleButton(binding.btnCallDtmf, open, "Hide Pad", "Keypad")
        }
    }

    private fun setupDtmfPad() {
        val keys = listOf('1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#')
        keys.forEach { ch ->
            val b = MaterialButton(this).apply {
                text = ch.toString()
                textSize = 18f
                cornerRadius = 999
                backgroundTintList = ColorStateList.valueOf(Color.parseColor("#1E293B"))
                setTextColor(Color.WHITE)
                setOnClickListener { sipService?.engine?.sendDtmf(ch) }
            }
            val lp = GridLayout.LayoutParams().apply {
                width = 0
                columnSpec = GridLayout.spec(GridLayout.UNDEFINED, 1f)
                setMargins(8, 6, 8, 6)
            }
            binding.dtmfPad.addView(b, lp)
        }
    }

    private fun requestRuntimePermissions() {
        val need = mutableListOf(Manifest.permission.RECORD_AUDIO, Manifest.permission.READ_CONTACTS)
        if (Build.VERSION.SDK_INT >= 31) need.add(Manifest.permission.BLUETOOTH_CONNECT)
        if (Build.VERSION.SDK_INT >= 33) need.add(Manifest.permission.POST_NOTIFICATIONS)
        val missing = need.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isNotEmpty()) permLauncher.launch(missing.toTypedArray())
    }

    override fun onDestroy() {
        stateJob?.cancel()
        runCatching { unbindService(conn) }
        super.onDestroy()
    }
}
