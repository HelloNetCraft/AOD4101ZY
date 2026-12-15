package com.odu.phone.ui

import android.app.AlertDialog
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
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
import com.odu.phone.data.OduStorage
import com.odu.phone.net.OduApiClient
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class SmsFragment : Fragment() {
    companion object {
        fun newInstance(preselectPeer: String): SmsFragment = SmsFragment().apply {
            arguments = Bundle().apply { putString("peer", preselectPeer) }
        }
    }

    private lateinit var storage: OduStorage
    private val api = OduApiClient()
    private lateinit var listLayout: LinearLayout
    private lateinit var statusTv: TextView
    private var mode = "conversations"
    private val fmt = SimpleDateFormat("MM-dd HH:mm", Locale.getDefault())

    override fun onCreateView(
        inflater: LayoutInflater,
        container: ViewGroup?,
        savedInstanceState: Bundle?
    ): View {
        val ctx = requireContext()
        storage = OduStorage(ctx)
        val root = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(20, 10, 20, 12)
        }

        statusTv = TextView(ctx).apply {
            text = "Loading SIM SMS Gateway..."
            textSize = 13f
            setTextColor(ContextCompat.getColor(ctx, R.color.odu_on_primary_container))
            setPadding(24, 14, 24, 14)
            background = GradientDrawable().apply {
                cornerRadius = 20f
                setColor(ContextCompat.getColor(ctx, R.color.odu_primary_container))
            }
        }
        root.addView(statusTv)

        val topRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val searchEt = EditText(ctx).apply {
            hint = "Search SMS messages..."
            setPadding(24, 18, 24, 18)
            background = GradientDrawable().apply {
                cornerRadius = 999f
                setColor(ContextCompat.getColor(ctx, R.color.odu_surface_tonal))
            }
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = 8 }
        }
        topRow.addView(searchEt)
        topRow.addView(MaterialButton(ctx).apply {
            text = "Find"
            cornerRadius = 999
            setOnClickListener { loadSms(searchEt.text.toString().trim()) }
        })
        topRow.addView(MaterialButton(ctx).apply {
            text = "Compose"
            cornerRadius = 999
            setOnClickListener { showComposeDialog(null) }
        })
        root.addView(topRow, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = 10
        })

        val tabs = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL }
        listOf("conversations" to "Threads", "in" to "Inbox", "out" to "Sent").forEach { (k, lbl) ->
            tabs.addView(MaterialButton(ctx, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
                text = lbl
                cornerRadius = 999
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = 6 }
                setOnClickListener {
                    mode = k
                    loadSms(searchEt.text.toString().trim())
                }
            })
        }
        root.addView(tabs, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = 6
        })

        val scroll = ScrollView(ctx)
        listLayout = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        scroll.addView(listLayout)
        root.addView(scroll, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f).apply { topMargin = 8 })

        viewLifecycleOwner.lifecycleScope.launch {
            (activity as? MainActivity)?.getService()?.smsEvents?.collectLatest {
                loadSms(searchEt.text.toString().trim())
            }
        }

        val initialPeer = arguments?.getString("peer")
        if (!initialPeer.isNullOrBlank()) showComposeDialog(initialPeer)
        loadSms("")
        return root
    }

    private fun loadSms(query: String) {
        val ctx = context ?: return
        val cfg = storage.loadConfig()
        viewLifecycleOwner.lifecycleScope.launch {
            runCatching {
                val st = api.getSmsStatus(cfg)
                statusTv.text = "SIM SMSC: ${st.smsc.ifEmpty { "-" }} · Unread: ${st.unread} · Total: ${st.total}"
                if (query.isNotEmpty() || mode != "conversations") {
                    val msgs = api.getMessages(cfg, direction = if (mode == "conversations") null else mode, query = query.ifEmpty { null })
                    renderMessagesFlat(msgs)
                } else {
                    renderConversations(api.getConversations(cfg))
                }
            }.onFailure {
                statusTv.text = "SMS Gateway: ${it.message}"
                listLayout.removeAllViews()
                listLayout.addView(TextView(ctx).apply {
                    text = "Configure ODU API Token in Settings and ensure phone is on ODU LAN."
                    gravity = Gravity.CENTER
                    setPadding(24, 48, 24, 16)
                })
            }
        }
    }

    private fun renderConversations(convs: List<com.odu.phone.data.SmsConversation>) {
        val ctx = context ?: return
        listLayout.removeAllViews()
        if (convs.isEmpty()) {
            listLayout.addView(TextView(ctx).apply { text = "No SMS conversations yet."; setPadding(16, 32, 16, 16) })
            return
        }
        convs.forEach { c ->
            val card = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(20, 18, 20, 18)
                background = GradientDrawable().apply {
                    cornerRadius = 24f
                    setColor(ContextCompat.getColor(ctx, R.color.odu_surface))
                }
                setOnClickListener { openThreadDialog(c.peer) }
            }
            val unreadTag = if (c.unreadCount > 0) " · ${c.unreadCount} NEW" else ""
            card.addView(TextView(ctx).apply {
                text = "${c.peer}$unreadTag · ${fmt.format(Date(c.timestampSec * 1000))}"
                textSize = 15f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_primary))
            })
            card.addView(TextView(ctx).apply {
                text = "${if (c.lastDirection == "out") "You: " else ""}${c.lastBody}"
                textSize = 13f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
            })
            listLayout.addView(card, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = 10
            })
        }
    }

    private fun renderMessagesFlat(msgs: List<com.odu.phone.data.SmsMessage>) {
        val ctx = context ?: return
        listLayout.removeAllViews()
        if (msgs.isEmpty()) {
            listLayout.addView(TextView(ctx).apply { text = "No messages found."; setPadding(16, 32, 16, 16) })
            return
        }
        msgs.forEach { m ->
            val card = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(20, 16, 20, 16)
                background = GradientDrawable().apply {
                    cornerRadius = 24f
                    setColor(ContextCompat.getColor(ctx, R.color.odu_surface))
                }
                setOnClickListener { openThreadDialog(m.peer) }
            }
            card.addView(TextView(ctx).apply {
                text = "${m.direction.uppercase()} · ${m.peer} · ${m.status} · ${fmt.format(Date(m.timestampSec * 1000))}"
                textSize = 12f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
            })
            card.addView(TextView(ctx).apply {
                text = m.body
                textSize = 15f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_primary))
            })
            listLayout.addView(card, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = 10
            })
        }
    }

    private fun openThreadDialog(peer: String) {
        val ctx = context ?: return
        val cfg = storage.loadConfig()
        viewLifecycleOwner.lifecycleScope.launch {
            runCatching {
                api.markConversationRead(cfg, peer)
                api.getMessages(cfg, peer = peer)
            }.onSuccess { msgs ->
                val box = LinearLayout(ctx).apply {
                    orientation = LinearLayout.VERTICAL
                    setPadding(24, 16, 24, 8)
                }
                val scroll = ScrollView(ctx)
                val msgList = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
                msgs.reversed().forEach { m ->
                    val line = LinearLayout(ctx).apply {
                        orientation = LinearLayout.HORIZONTAL
                        setPadding(10, 10, 10, 10)
                    }
                    line.addView(TextView(ctx).apply {
                        text = "[${if (m.direction == "out") "You" else peer}] ${m.body}\n(${m.status} · ${fmt.format(Date(m.timestampSec * 1000))})"
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                    })
                    line.addView(MaterialButton(ctx, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
                        text = "Del"
                        setOnClickListener {
                            viewLifecycleOwner.lifecycleScope.launch {
                                runCatching { api.deleteMessage(cfg, m.id) }
                                    .onSuccess {
                                        Toast.makeText(ctx, "Deleted", Toast.LENGTH_SHORT).show()
                                        loadSms("")
                                    }
                            }
                        }
                    })
                    msgList.addView(line)
                }
                scroll.addView(msgList)
                box.addView(scroll, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 460))
                val replyEt = EditText(ctx).apply { hint = "Type reply..." }
                box.addView(replyEt)

                AlertDialog.Builder(ctx)
                    .setTitle("Thread: $peer")
                    .setView(box)
                    .setPositiveButton("Send Reply") { _, _ ->
                        val body = replyEt.text.toString().trim()
                        if (body.isNotEmpty()) sendNow(peer, body)
                    }
                    .setNegativeButton("Close") { _, _ -> loadSms("") }
                    .show()
            }.onFailure {
                Toast.makeText(ctx, "Thread error: ${it.message}", Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun showComposeDialog(prefillTo: String?) {
        val ctx = requireContext()
        val box = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(32, 20, 32, 10)
        }
        val toEt = EditText(ctx).apply {
            hint = "Recipient (+91...)"
            setText(prefillTo ?: "")
        }
        val bodyEt = EditText(ctx).apply {
            hint = "Message text (GSM-7 or Unicode)"
            minLines = 3
        }
        box.addView(toEt)
        box.addView(bodyEt)

        AlertDialog.Builder(ctx)
            .setTitle("Send SMS via ODU SIM")
            .setView(box)
            .setPositiveButton("Send") { _, _ ->
                val to = toEt.text.toString().trim()
                val text = bodyEt.text.toString()
                if (to.isNotEmpty() && text.isNotEmpty()) sendNow(to, text)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun sendNow(to: String, text: String) {
        val ctx = context ?: return
        val cfg = storage.loadConfig()
        viewLifecycleOwner.lifecycleScope.launch {
            runCatching { api.sendSms(cfg, to, text) }
                .onSuccess {
                    Toast.makeText(ctx, "SMS ${it.status} to ${it.peer}", Toast.LENGTH_SHORT).show()
                    loadSms("")
                }
                .onFailure {
                    Toast.makeText(ctx, "Send failed: ${it.message}", Toast.LENGTH_LONG).show()
                }
        }
    }
}
