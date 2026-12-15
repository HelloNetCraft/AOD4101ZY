package com.odu.phone.ui

import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.InputType
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.ContextCompat
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import com.odu.phone.R
import com.odu.phone.data.OduConfig
import com.odu.phone.data.OduStorage
import com.odu.phone.net.OduApiClient
import kotlinx.coroutines.launch

class SettingsFragment : Fragment() {
    override fun onCreateView(
        inflater: LayoutInflater,
        container: ViewGroup?,
        savedInstanceState: Bundle?
    ): View {
        val ctx = requireContext()
        val storage = OduStorage(ctx)
        val api = OduApiClient()
        val cfg = storage.loadConfig()

        val scroll = ScrollView(ctx)
        val root = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(24, 16, 24, 24)
        }
        scroll.addView(root)

        fun cardBox(title: String): LinearLayout {
            val box = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(24, 20, 24, 20)
                background = GradientDrawable().apply {
                    cornerRadius = 24f
                    setColor(ContextCompat.getColor(ctx, R.color.odu_surface))
                }
            }
            box.addView(TextView(ctx).apply {
                text = title
                textSize = 15f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_primary))
                setPadding(0, 0, 0, 10)
            })
            root.addView(box, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = 14
            })
            return box
        }

        fun labeledInput(parent: LinearLayout, label: String, value: String, password: Boolean = false, number: Boolean = false): EditText {
            parent.addView(TextView(ctx).apply {
                text = label
                textSize = 12f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
                setPadding(0, 10, 0, 2)
            })
            return EditText(ctx).apply {
                setText(value)
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_primary))
                if (password) inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
                else if (number) inputType = InputType.TYPE_CLASS_NUMBER
                parent.addView(this)
            }
        }

        val gwCard = cardBox("ODU Gateway & SIP Server")
        val hostEt = labeledInput(gwCard, "ODU Server IP (LAN)", cfg.host)
        val portEt = labeledInput(gwCard, "SIP Port", cfg.sipPort.toString(), number = true)
        val extEt = labeledInput(gwCard, "SIP Extension (1001, 1002, or 1003)", cfg.extension)
        val sipPwEt = labeledInput(gwCard, "SIP Password (LuCI -> Modem -> VoIP Phone)", cfg.sipPassword, password = true)
        val tokenEt = labeledInput(gwCard, "API Bearer Token (LuCI -> Modem -> SMS Gateway)", cfg.apiToken, password = true)
        val httpsCb = CheckBox(ctx).apply {
            text = "Use HTTPS for /api calls"
            isChecked = cfg.useHttpsApi
        }
        gwCard.addView(httpsCb)

        gwCard.addView(MaterialButton(ctx).apply {
            text = "Save & Connect SIP"
            cornerRadius = 999
            setOnClickListener {
                val updated = OduConfig(
                    host = hostEt.text.toString().trim().ifEmpty { "192.168.0.1" },
                    sipPort = portEt.text.toString().toIntOrNull() ?: 5060,
                    extension = extEt.text.toString().trim().ifEmpty { "1001" },
                    sipPassword = sipPwEt.text.toString(),
                    apiToken = tokenEt.text.toString().trim(),
                    useHttpsApi = httpsCb.isChecked
                )
                storage.saveConfig(updated)
                (activity as? MainActivity)?.getService()?.reloadConfig()
                Toast.makeText(ctx, "Saved & registering SIP...", Toast.LENGTH_SHORT).show()
            }
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { topMargin = 14 })

        val diagCard = cardBox("Hardware & Gateway Diagnostics")
        val resultTv = TextView(ctx).apply {
            text = "Tap 'Run Live Diagnostics' to inspect ODU SMS, Asterisk PBX, and cellular hardware voice capability."
            textSize = 13f
            setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
            setPadding(0, 8, 0, 10)
        }
        diagCard.addView(MaterialButton(ctx).apply {
            text = "Run Live Diagnostics"
            cornerRadius = 999
            setOnClickListener {
                val cur = storage.loadConfig()
                resultTv.text = "Querying http://${cur.host}/api ..."
                viewLifecycleOwner.lifecycleScope.launch {
                    runCatching {
                        val s = api.getSmsStatus(cur)
                        val v = api.getVoipStatus(cur)
                        val blockerText = if (v.blockers.isNotEmpty()) "\nBlockers:\n• " + v.blockers.joinToString("\n• ") else ""
                        "SMS Gateway: ${if (s.ready) "READY" else "WAITING"} (SMSC ${s.smsc}, ${s.total} msgs)\n" +
                            "Asterisk PBX: ${if (v.running) "RUNNING" else "STOPPED"} (${v.server}:${v.sipPort})\n" +
                            "Cellular SIM Voice: ${if (v.cellularVoiceSupported) "SUPPORTED" else "UNSUPPORTED"}\n" +
                            "Detail: ${v.cellularVoiceReason}$blockerText"
                    }.onSuccess { resultTv.text = it }
                        .onFailure { resultTv.text = "Diagnostics Failed: ${it.message}" }
                }
            }
        })
        diagCard.addView(resultTv)

        return scroll
    }
}
