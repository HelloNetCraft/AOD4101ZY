package com.odu.phone.sip

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.odu.phone.data.CallDirection
import com.odu.phone.data.CallHistoryItem
import com.odu.phone.data.OduConfig
import com.odu.phone.data.OduStorage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.linphone.core.Account
import org.linphone.core.AudioDevice
import org.linphone.core.Call
import org.linphone.core.Core
import org.linphone.core.CoreListenerStub
import org.linphone.core.Factory
import org.linphone.core.Reason
import org.linphone.core.RegistrationState
import java.util.UUID

data class SipUiState(
    val regLabel: String = "Configure ODU",
    val regOk: Boolean = false,
    val callState: String = "IDLE", // IDLE, DIALING, RINGING, INCOMING, CONNECTED, PAUSED
    val peerNumber: String = "",
    val peerName: String = "",
    val callSeconds: Int = 0,
    val isMuted: Boolean = false,
    val isSpeaker: Boolean = false,
    val isBluetooth: Boolean = false,
    val hasBluetooth: Boolean = false,
    val isHeld: Boolean = false,
    val lastCallError: String = ""
)

class OduSipEngine(
    private val context: Context,
    private val storage: OduStorage,
    private val onIncomingCallNotify: (String) -> Unit,
    private val onCallEndedNotify: () -> Unit
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var core: Core? = null
    private var activeCall: Call? = null
    private var activeDirection: CallDirection = CallDirection.OUTGOING
    private var activeWasConnected = false
    private var activeStartMs = 0L

    private val _state = MutableStateFlow(SipUiState())
    val state: StateFlow<SipUiState> = _state

    private val timerRunnable = object : Runnable {
        override fun run() {
            val cur = activeCall
            if (cur != null && (cur.state == Call.State.StreamsRunning || cur.state == Call.State.Paused)) {
                _state.value = _state.value.copy(
                    callSeconds = cur.duration,
                    hasBluetooth = hasBluetoothDevice()
                )
            }
            mainHandler.postDelayed(this, 1000L)
        }
    }

    private val coreListener = object : CoreListenerStub() {
        override fun onAccountRegistrationStateChanged(
            core: Core,
            account: Account,
            state: RegistrationState,
            message: String
        ) {
            val ext = account.params.identityAddress?.username ?: ""
            val label = when (state) {
                RegistrationState.Ok -> "Registered · Ext $ext"
                RegistrationState.Progress -> "Connecting..."
                RegistrationState.Refreshing -> "Refreshing..."
                RegistrationState.Failed -> "SIP Offline ($message)"
                RegistrationState.Cleared -> "Unregistered"
                RegistrationState.None -> "Idle"
            }
            _state.value = _state.value.copy(regLabel = label, regOk = (state == RegistrationState.Ok))
        }

        override fun onCallStateChanged(
            core: Core,
            call: Call,
            state: Call.State,
            message: String
        ) {
            val peer = call.remoteAddress.username?.ifEmpty { null }
                ?: call.remoteAddress.asStringUriOnly()
            val name = storage.resolveName(peer)

            when (state) {
                Call.State.IncomingReceived -> {
                    activeCall = call
                    activeDirection = CallDirection.INCOMING
                    activeWasConnected = false
                    activeStartMs = System.currentTimeMillis()
                    _state.value = _state.value.copy(
                        callState = "INCOMING",
                        peerNumber = peer,
                        peerName = name,
                        callSeconds = 0,
                        isMuted = false,
                        isSpeaker = false,
                        isBluetooth = false,
                        hasBluetooth = hasBluetoothDevice(),
                        isHeld = false,
                        lastCallError = ""
                    )
                    onIncomingCallNotify(if (name != peer) "$name ($peer)" else peer)
                }

                Call.State.OutgoingInit, Call.State.OutgoingProgress -> {
                    activeCall = call
                    activeDirection = CallDirection.OUTGOING
                    activeWasConnected = false
                    activeStartMs = System.currentTimeMillis()
                    _state.value = _state.value.copy(
                        callState = "DIALING",
                        peerNumber = peer,
                        peerName = name,
                        callSeconds = 0,
                        hasBluetooth = hasBluetoothDevice(),
                        isHeld = false,
                        lastCallError = ""
                    )
                }

                Call.State.OutgoingRinging -> {
                    activeCall = call
                    _state.value = _state.value.copy(callState = "RINGING")
                }

                Call.State.Connected, Call.State.StreamsRunning -> {
                    activeCall = call
                    activeWasConnected = true
                    _state.value = _state.value.copy(
                        callState = "CONNECTED",
                        peerNumber = peer,
                        peerName = name,
                        isMuted = !core.isMicEnabled,
                        hasBluetooth = hasBluetoothDevice(),
                        isHeld = false
                    )
                }

                Call.State.Paused, Call.State.Pausing -> {
                    activeCall = call
                    _state.value = _state.value.copy(callState = "PAUSED", isHeld = true)
                }

                Call.State.Error -> {
                    _state.value = _state.value.copy(lastCallError = message.ifEmpty { "Call failed" })
                }

                Call.State.End, Call.State.Released -> {
                    val dur = if (activeWasConnected) call.duration else 0
                    val dir = if (activeDirection == CallDirection.INCOMING && !activeWasConnected) {
                        CallDirection.MISSED
                    } else {
                        activeDirection
                    }
                    if (activeStartMs > 0L) {
                        storage.addHistory(
                            CallHistoryItem(
                                id = UUID.randomUUID().toString(),
                                peer = peer,
                                name = name,
                                direction = dir,
                                timestampMs = activeStartMs,
                                durationSec = dur,
                                status = _state.value.lastCallError.ifEmpty { dir.name }
                            )
                        )
                    }
                    activeCall = null
                    activeStartMs = 0L
                    activeWasConnected = false
                    setAudioRoute(speaker = false, bluetooth = false)
                    _state.value = _state.value.copy(
                        callState = "IDLE",
                        peerNumber = "",
                        peerName = "",
                        callSeconds = 0,
                        isMuted = false,
                        isSpeaker = false,
                        isBluetooth = false,
                        isHeld = false
                    )
                    onCallEndedNotify()
                }
                else -> {}
            }
        }
    }

    fun start(cfg: OduConfig) {
        stop()
        val factory = Factory.instance()
        val c = factory.createCore(null, null, context)
        c.addListener(coreListener)

        val tp = c.transports
        tp.udpPort = -1
        tp.tcpPort = -1
        tp.tlsPort = -1
        c.transports = tp

        for (pt in c.audioPayloadTypes) {
            pt.enable(pt.mimeType.equals("PCMU", ignoreCase = true) || pt.mimeType.equals("PCMA", ignoreCase = true))
        }

        if (cfg.extension.isNotBlank() && cfg.sipPassword.isNotBlank() && cfg.host.isNotBlank()) {
            val auth = factory.createAuthInfo(cfg.extension, null, cfg.sipPassword, null, null, cfg.host)
            c.addAuthInfo(auth)

            val params = c.createAccountParams()
            params.identityAddress = factory.createAddress("sip:${cfg.extension}@${cfg.host}")
            params.serverAddress = factory.createAddress("sip:${cfg.host}:${cfg.sipPort};transport=udp")
            params.isRegisterEnabled = true
            params.expires = 120
            val account = c.createAccount(params)
            c.addAccount(account)
            c.defaultAccount = account
        } else {
            _state.value = _state.value.copy(regLabel = "Set SIP password", regOk = false)
        }

        c.isAutoIterateEnabled = true
        c.start()
        core = c
        mainHandler.postDelayed(timerRunnable, 1000L)
    }

    fun refreshRegistration() {
        core?.refreshRegisters()
    }

    fun makeCall(destination: String) {
        val c = core ?: return
        val cfg = storage.loadConfig()
        val clean = destination.trim()
        if (clean.isEmpty()) return
        val uri = if (clean.startsWith("sip:")) clean else "sip:$clean@${cfg.host}:${cfg.sipPort}"
        val addr = c.interpretUrl(uri) ?: return
        c.inviteAddress(addr)
    }

    fun answer() {
        activeCall?.accept()
    }

    fun hangupOrReject() {
        val call = activeCall ?: return
        if (call.state == Call.State.IncomingReceived) {
            call.decline(Reason.Declined)
        } else {
            call.terminate()
        }
    }

    fun toggleMute() {
        val c = core ?: return
        c.isMicEnabled = !c.isMicEnabled
        _state.value = _state.value.copy(isMuted = !c.isMicEnabled)
    }

    fun toggleHold() {
        val call = activeCall ?: return
        if (_state.value.isHeld) {
            call.resume()
        } else {
            call.pause()
        }
    }

    fun toggleSpeaker() {
        val next = !_state.value.isSpeaker
        setAudioRoute(speaker = next, bluetooth = false)
        _state.value = _state.value.copy(isSpeaker = next, isBluetooth = false)
    }

    fun toggleBluetooth() {
        val next = !_state.value.isBluetooth
        setAudioRoute(speaker = false, bluetooth = next)
        _state.value = _state.value.copy(isBluetooth = next, isSpeaker = false)
    }

    private fun hasBluetoothDevice(): Boolean {
        val c = core
        if (c != null && c.audioDevices.any { it.type == AudioDevice.Type.Bluetooth }) {
            return true
        }
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            am.availableCommunicationDevices.any {
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO || it.type == AudioDeviceInfo.TYPE_BLE_HEADSET
            }
        } else {
            @Suppress("DEPRECATION")
            am.isBluetoothScoAvailableOffCall
        }
    }

    private fun setAudioRoute(speaker: Boolean, bluetooth: Boolean) {
        val c = core
        if (c != null) {
            val desiredType = when {
                bluetooth -> AudioDevice.Type.Bluetooth
                speaker -> AudioDevice.Type.Speaker
                else -> AudioDevice.Type.Earpiece
            }
            val dev = c.audioDevices.firstOrNull {
                it.type == desiredType && (it.capabilities == AudioDevice.Capabilities.CapabilityPlay ||
                    it.capabilities == AudioDevice.Capabilities.CapabilityAll)
            }
            if (dev != null) c.outputAudioDevice = dev
        }
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val targetType = when {
                bluetooth -> AudioDeviceInfo.TYPE_BLUETOOTH_SCO
                speaker -> AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                else -> AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
            }
            val match = am.availableCommunicationDevices.firstOrNull { it.type == targetType }
            if (match != null) {
                am.setCommunicationDevice(match)
            } else if (!speaker && !bluetooth) {
                am.clearCommunicationDevice()
            }
        } else {
            @Suppress("DEPRECATION")
            am.isSpeakerphoneOn = speaker
        }
    }

    fun sendDtmf(digit: Char) {
        activeCall?.sendDtmf(digit)
    }

    fun clearLastError() {
        _state.value = _state.value.copy(lastCallError = "")
    }

    fun stop() {
        mainHandler.removeCallbacks(timerRunnable)
        core?.let {
            it.removeListener(coreListener)
            it.stop()
        }
        core = null
        activeCall = null
    }
}
