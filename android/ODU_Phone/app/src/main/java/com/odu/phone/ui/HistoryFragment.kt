package com.odu.phone.ui

import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.ContextCompat
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import com.odu.phone.R
import com.odu.phone.data.CallDirection
import com.odu.phone.data.OduStorage
import com.odu.phone.net.OduApiClient
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class HistoryFragment : Fragment() {
    private lateinit var storage: OduStorage
    private val api = OduApiClient()
    private lateinit var listLayout: LinearLayout
    private val fmt = SimpleDateFormat("MMM dd · HH:mm", Locale.getDefault())

    override fun onCreateView(
        inflater: LayoutInflater,
        container: ViewGroup?,
        savedInstanceState: Bundle?
    ): View {
        val ctx = requireContext()
        storage = OduStorage(ctx)
        val root = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(20, 12, 20, 12)
        }

        val bar = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        bar.addView(MaterialButton(ctx).apply {
            text = "Sync ODU PBX Logs"
            cornerRadius = 999
            backgroundTintList = ColorStateList.valueOf(ContextCompat.getColor(ctx, R.color.odu_surface_tonal))
            setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_primary))
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = 8 }
            setOnClickListener { loadRemoteCdr() }
        })
        bar.addView(MaterialButton(ctx, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
            text = "Clear"
            cornerRadius = 999
            setOnClickListener {
                storage.saveHistory(emptyList())
                renderLocal()
            }
        })
        root.addView(bar)

        val scroll = ScrollView(ctx)
        listLayout = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        scroll.addView(listLayout)
        root.addView(scroll, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f).apply { topMargin = 8 })

        renderLocal()
        return root
    }

    override fun onResume() {
        super.onResume()
        renderLocal()
    }

    private fun renderLocal() {
        val ctx = context ?: return
        listLayout.removeAllViews()
        val items = storage.loadHistory()
        if (items.isEmpty()) {
            listLayout.addView(TextView(ctx).apply {
                text = "No recent calls.\nPlace a local VoIP call (1002 or 600 Echo) or sync ODU PBX CDR."
                gravity = Gravity.CENTER
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
                setPadding(24, 64, 24, 24)
            })
            return
        }
        items.forEach { h ->
            val card = LinearLayout(ctx).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(20, 16, 16, 16)
                background = GradientDrawable().apply {
                    cornerRadius = 24f
                    setColor(ContextCompat.getColor(ctx, R.color.odu_surface))
                }
            }
            val (arrow, colHex) = when (h.direction) {
                CallDirection.INCOMING -> "↙" to "#146C2E"
                CallDirection.OUTGOING -> "↗" to "#0B57D0"
                CallDirection.MISSED -> "✕" to "#B3261E"
            }
            val iconTv = TextView(ctx).apply {
                text = arrow
                textSize = 18f
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor(colHex))
                }
            }
            card.addView(iconTv, LinearLayout.LayoutParams(84, 84).apply { marginEnd = 18 })

            val resolved = storage.resolveName(h.peer)
            val label = if (resolved != h.peer) resolved else h.peer
            val col = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            col.addView(TextView(ctx).apply {
                text = label
                textSize = 16f
                setTextColor(if (h.direction == CallDirection.MISSED) Color.parseColor("#B3261E") else ContextCompat.getColor(ctx, R.color.odu_text_primary))
            })
            col.addView(TextView(ctx).apply {
                text = "${fmt.format(Date(h.timestampMs))} · ${h.durationSec}s · ${h.status}"
                textSize = 12f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
            })
            card.addView(col)
            card.addView(MaterialButton(ctx).apply {
                text = "Call"
                cornerRadius = 999
                backgroundTintList = ColorStateList.valueOf(ContextCompat.getColor(ctx, R.color.odu_primary_container))
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_on_primary_container))
                setOnClickListener { (activity as? MainActivity)?.placeCall(h.peer) }
            })
            listLayout.addView(card, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = 10
            })
        }
    }

    private fun loadRemoteCdr() {
        val ctx = context ?: return
        val cfg = storage.loadConfig()
        viewLifecycleOwner.lifecycleScope.launch {
            runCatching { api.getRemoteCdrCalls(cfg) }
                .onSuccess { calls ->
                    listLayout.removeAllViews()
                    listLayout.addView(TextView(ctx).apply {
                        text = "ODU Asterisk CDR (${calls.size} records)"
                        textSize = 14f
                        setTextColor(ContextCompat.getColor(ctx, R.color.odu_primary))
                        setPadding(8, 12, 8, 12)
                    })
                    calls.forEach { o ->
                        val src = o.optString("src")
                        val dst = o.optString("dst")
                        val disp = o.optString("disposition")
                        val bill = o.optInt("billsec")
                        val ts = o.optString("start_ts")
                        val card = LinearLayout(ctx).apply {
                            orientation = LinearLayout.HORIZONTAL
                            gravity = Gravity.CENTER_VERTICAL
                            setPadding(20, 16, 16, 16)
                            background = GradientDrawable().apply {
                                cornerRadius = 24f
                                setColor(ContextCompat.getColor(ctx, R.color.odu_surface))
                            }
                        }
                        card.addView(TextView(ctx).apply {
                            text = "$src → $dst\n$ts · ${bill}s · $disp"
                            textSize = 14f
                            setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_primary))
                            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                        })
                        val callBack = if (src == cfg.extension) dst else src
                        card.addView(MaterialButton(ctx).apply {
                            text = "Call"
                            cornerRadius = 999
                            backgroundTintList = ColorStateList.valueOf(ContextCompat.getColor(ctx, R.color.odu_primary_container))
                            setTextColor(ContextCompat.getColor(ctx, R.color.odu_on_primary_container))
                            setOnClickListener { (activity as? MainActivity)?.placeCall(callBack) }
                        })
                        listLayout.addView(card, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                            bottomMargin = 10
                        })
                    }
                }
                .onFailure {
                    Toast.makeText(ctx, "CDR fetch failed: ${it.message}", Toast.LENGTH_LONG).show()
                }
        }
    }
}
