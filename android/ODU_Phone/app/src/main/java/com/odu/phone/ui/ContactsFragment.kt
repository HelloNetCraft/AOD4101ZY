package com.odu.phone.ui

import android.Manifest
import android.app.AlertDialog
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.fragment.app.Fragment
import com.google.android.material.button.MaterialButton
import com.odu.phone.R
import com.odu.phone.data.ContactItem
import com.odu.phone.data.OduStorage
import java.util.UUID

class ContactsFragment : Fragment() {
    private lateinit var storage: OduStorage
    private lateinit var listLayout: LinearLayout
    private lateinit var permCard: LinearLayout
    private var query = ""

    private val contactPermLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { refresh() }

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

        val topRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val searchEt = EditText(ctx).apply {
            hint = "Search contacts & ODU extensions"
            setPadding(28, 22, 28, 22)
            background = GradientDrawable().apply {
                cornerRadius = 999f
                setColor(ContextCompat.getColor(ctx, R.color.odu_surface_tonal))
            }
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = 10
            }
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
                override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {
                    query = s?.toString().orEmpty().trim()
                    refresh()
                }
                override fun afterTextChanged(s: Editable?) {}
            })
        }
        val addBtn = MaterialButton(ctx).apply {
            text = "+ New"
            cornerRadius = 999
            setOnClickListener { showAddDialog() }
        }
        topRow.addView(searchEt)
        topRow.addView(addBtn)
        root.addView(topRow)

        permCard = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(24, 16, 20, 16)
            background = GradientDrawable().apply {
                cornerRadius = 24f
                setColor(ContextCompat.getColor(ctx, R.color.odu_primary_container))
            }
        }
        permCard.addView(TextView(ctx).apply {
            text = "Allow Contacts access to display your phone address book"
            textSize = 13f
            setTextColor(ContextCompat.getColor(ctx, R.color.odu_on_primary_container))
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        permCard.addView(MaterialButton(ctx).apply {
            text = "Allow"
            cornerRadius = 999
            setOnClickListener { contactPermLauncher.launch(Manifest.permission.READ_CONTACTS) }
        })
        root.addView(permCard, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = 10
        })

        val scroll = ScrollView(ctx)
        listLayout = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        scroll.addView(listLayout)
        root.addView(scroll, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f).apply {
            topMargin = 8
        })

        refresh()
        return root
    }

    private fun refresh() {
        val ctx = context ?: return
        val hasPerm = ContextCompat.checkSelfPermission(ctx, Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED
        permCard.visibility = if (hasPerm) View.GONE else View.VISIBLE

        listLayout.removeAllViews()
        val combined = (storage.loadContacts() + storage.loadPhoneContacts()).filter {
            query.isEmpty() || it.name.contains(query, true) || it.number.contains(query, true)
        }
        if (combined.isEmpty()) {
            listLayout.addView(TextView(ctx).apply {
                text = "No matching contacts."
                gravity = Gravity.CENTER
                setPadding(16, 48, 16, 16)
            })
            return
        }

        combined.forEach { c ->
            val card = LinearLayout(ctx).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(20, 18, 16, 18)
                background = GradientDrawable().apply {
                    cornerRadius = 24f
                    setColor(ContextCompat.getColor(ctx, R.color.odu_surface))
                }
            }
            val avatar = TextView(ctx).apply {
                text = c.name.take(1).uppercase()
                textSize = 16f
                gravity = Gravity.CENTER
                setTextColor(Color.WHITE)
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(ContextCompat.getColor(ctx, if (c.source == "ODU") R.color.odu_primary else R.color.odu_call_green))
                }
            }
            card.addView(avatar, LinearLayout.LayoutParams(96, 96).apply { marginEnd = 20 })

            val col = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            }
            col.addView(TextView(ctx).apply {
                text = c.name
                textSize = 16f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_primary))
            })
            col.addView(TextView(ctx).apply {
                text = "${c.number} · ${c.source}"
                textSize = 13f
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_text_secondary))
            })
            card.addView(col)

            card.addView(MaterialButton(ctx).apply {
                text = "Call"
                cornerRadius = 999
                backgroundTintList = ColorStateList.valueOf(ContextCompat.getColor(ctx, R.color.odu_primary_container))
                setTextColor(ContextCompat.getColor(ctx, R.color.odu_on_primary_container))
                setOnClickListener { (activity as? MainActivity)?.placeCall(c.number) }
            })
            card.addView(MaterialButton(ctx, null, com.google.android.material.R.attr.materialButtonOutlinedStyle).apply {
                text = "SMS"
                strokeWidth = 0
                setOnClickListener { (activity as? MainActivity)?.openSmsForPeer(c.number) }
            })

            if (c.source != "Phone") {
                card.setOnLongClickListener {
                    AlertDialog.Builder(ctx)
                        .setTitle("Delete ${c.name}?")
                        .setPositiveButton("Delete") { _, _ ->
                            val all = storage.loadContacts().filterNot { it.id == c.id }
                            storage.saveContacts(all)
                            refresh()
                        }
                        .setNegativeButton("Cancel", null)
                        .show()
                    true
                }
            }

            listLayout.addView(card, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = 10
            })
        }
    }

    private fun showAddDialog() {
        val ctx = requireContext()
        val box = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(36, 20, 36, 10)
        }
        val nameEt = EditText(ctx).apply { hint = "Name" }
        val numEt = EditText(ctx).apply { hint = "Number / Extension" }
        val noteEt = EditText(ctx).apply { hint = "Notes (optional)" }
        box.addView(nameEt)
        box.addView(numEt)
        box.addView(noteEt)

        AlertDialog.Builder(ctx)
            .setTitle("Add ODU Contact")
            .setView(box)
            .setPositiveButton("Save") { _, _ ->
                val n = nameEt.text.toString().trim()
                val num = numEt.text.toString().trim()
                if (n.isNotEmpty() && num.isNotEmpty()) {
                    val list = storage.loadContacts()
                    list.add(ContactItem(UUID.randomUUID().toString(), n, num, noteEt.text.toString().trim(), "Saved"))
                    storage.saveContacts(list)
                    refresh()
                }
            }
            .setNegativeButton("Cancel", null)
            .show()
    }
}
