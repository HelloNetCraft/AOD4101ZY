package com.odu.phone.ui

import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.GridLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.ContextCompat
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import com.google.android.material.chip.Chip
import com.google.android.material.chip.ChipGroup
import com.odu.phone.R
import com.odu.phone.data.OduStorage
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

class DialerFragment : Fragment() {
    override fun onCreateView(
        inflater: LayoutInflater,
        container: ViewGroup?,
        savedInstanceState: Bundle?
    ): View {
        val ctx = requireContext()
        val storage = OduStorage(ctx)
        val root = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(24, 10, 24, 16)
        }

        // Gateway capability info banner
        val bannerTv = TextView(ctx).apply {
            text = "LAN SIP Gateway · Dial 1001–1003 or 600 (Echo) · Cellular PSTN unsupported on hardware"
            textSize = 12f
            setTextColor(ContextCompat.getColor(ctx, R.color.odu_on_primary_container))
            setPadding(24, 14, 24, 14)
            background = GradientDrawable().apply {
                cornerRadius = 24f
                setColor(ContextCompat.getColor(ctx, R.color.odu_primary_container))
            }
        }
        root.addView(bannerTv, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = 10
        })

        viewLifecycleOwner.lifecycleScope.launch {
            (activity as? MainActivity)?.getService()?.voipStatus?.collectLatest { vs ->
                if (vs != null && !vs.cellularVoiceSupported) {
                    bannerTv.text = "LAN VoIP PBX active (1001–1003, 600 Echo, 601 Tone) · Cellular SIM calling blocked (+CAVIMS: 0)"
                }
            }
        }

        // Large Google Phone-style number field + backspace
        val displayCard = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(12, 8, 8, 4)
        }
        val numberEt = EditText(ctx).apply {
            hint = "Enter number or ext"
            textSize = 32f
            typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
            gravity = Gravity.CENTER
            background = null
            inputType = InputType.TYPE_CLASS_PHONE
            showSoftInputOnFocus = false
            setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_primary))
            setHintTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        val backBtn = MaterialButton(ctx, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
            text = "⌫"
            textSize = 18f
            strokeWidth = 0
            minimumWidth = 0
            setPadding(22, 12, 22, 12)
            setOnClickListener {
                it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                val cur = numberEt.text.toString()
                if (cur.isNotEmpty()) {
                    numberEt.setText(cur.dropLast(1))
                    numberEt.setSelection(numberEt.text.length)
                }
            }
            setOnLongClickListener {
                numberEt.setText("")
                true
            }
        }
        displayCard.addView(numberEt)
        displayCard.addView(backBtn)
        root.addView(displayCard)

        val matchTv = TextView(ctx).apply {
            text = ""
            gravity = Gravity.CENTER
            textSize = 13f
            setTextColor(ContextCompat.getColor(ctx, R.color.odu_primary))
            setPadding(0, 0, 0, 8)
        }
        root.addView(matchTv)

        numberEt.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
            override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {
                val txt = s?.toString()?.trim().orEmpty()
                if (txt.isEmpty()) {
                    matchTv.text = ""
                } else {
                    val resolved = storage.resolveName(txt)
                    matchTv.text = if (resolved != txt) resolved else if (txt.matches(Regex("^100[1-3]$"))) "ODU LAN Extension" else ""
                }
            }
            override fun afterTextChanged(s: Editable?) {}
        })

        // Quick LAN extension chips
        val chips = ChipGroup(ctx).apply { isSingleLine = true }
        listOf("1002" to "Ext 1002", "1003" to "Ext 1003", "600" to "Echo 600", "601" to "Tone 601").forEach { (ext, lbl) ->
            chips.addView(Chip(ctx).apply {
                text = lbl
                textSize = 12f
                setOnClickListener {
                    numberEt.setText(ext)
                    numberEt.setSelection(ext.length)
                }
            })
        }
        root.addView(chips, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            bottomMargin = 8
        })

        // 3x4 Circular Tonal Dialpad
        val keypad = GridLayout(ctx).apply {
            columnCount = 3
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        val keys = listOf(
            "1" to " ", "2" to "ABC", "3" to "DEF",
            "4" to "GHI", "5" to "JKL", "6" to "MNO",
            "7" to "PQRS", "8" to "TUV", "9" to "WXYZ",
            "*" to " ", "0" to "+", "#" to " "
        )
        val tonalColor = ContextCompat.getColor(ctx, R.color.odu_surface_tonal)
        val txtColor = ContextCompat.getColor(ctx, R.color.odu_text_primary)
        keys.forEach { (digit, sub) ->
            val btn = MaterialButton(ctx).apply {
                text = if (sub == " ") digit else "$digit\n$sub"
                textSize = 20f
                isAllCaps = false
                cornerRadius = 999
                backgroundTintList = ColorStateList.valueOf(tonalColor)
                setTextColor(txtColor)
                setPadding(4, 6, 4, 6)
                setOnClickListener {
                    it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    numberEt.append(digit)
                }
                if (digit == "0") {
                    setOnLongClickListener {
                        it.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        numberEt.append("+")
                        true
                    }
                }
            }
            val lp = GridLayout.LayoutParams().apply {
                width = 0
                height = 0
                columnSpec = GridLayout.spec(GridLayout.UNDEFINED, 1f)
                rowSpec = GridLayout.spec(GridLayout.UNDEFINED, 1f)
                setMargins(10, 6, 10, 6)
            }
            keypad.addView(btn, lp)
        }
        root.addView(keypad)

        // Centered Pill Green Call Button
        val callBtn = MaterialButton(ctx).apply {
            text = "Call"
            textSize = 18f
            cornerRadius = 999
            backgroundTintList = ColorStateList.valueOf(ContextCompat.getColor(ctx, R.color.odu_call_green))
            setTextColor(Color.WHITE)
            setPadding(56, 20, 56, 20)
            setOnClickListener {
                val target = numberEt.text.toString().trim()
                if (target.isEmpty()) {
                    Toast.makeText(ctx, "Enter a number or extension", Toast.LENGTH_SHORT).show()
                } else {
                    (activity as? MainActivity)?.placeCall(target)
                }
            }
        }
        root.addView(callBtn, LinearLayout.LayoutParams(220, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            topMargin = 12
        })

        return root
    }
}
