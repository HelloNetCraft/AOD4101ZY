package com.odu.phone.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.ContactsContract
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

class OduStorage(private val context: Context) {
    private val prefs = context.getSharedPreferences("odu_phone_prefs", Context.MODE_PRIVATE)

    fun loadConfig(): OduConfig = OduConfig(
        host = prefs.getString("host", "192.168.0.1") ?: "192.168.0.1",
        sipPort = prefs.getInt("sip_port", 5060),
        extension = prefs.getString("extension", "1001") ?: "1001",
        sipPassword = prefs.getString("sip_password", "") ?: "",
        apiToken = prefs.getString("api_token", "") ?: "",
        useHttpsApi = prefs.getBoolean("use_https_api", false)
    )

    fun saveConfig(cfg: OduConfig) {
        prefs.edit()
            .putString("host", cfg.host.trim().ifEmpty { "192.168.0.1" })
            .putInt("sip_port", cfg.sipPort)
            .putString("extension", cfg.extension.trim().ifEmpty { "1001" })
            .putString("sip_password", cfg.sipPassword)
            .putString("api_token", cfg.apiToken.trim())
            .putBoolean("use_https_api", cfg.useHttpsApi)
            .apply()
    }

    fun getLastNotifiedSmsId(): Int = prefs.getInt("last_sms_id", 0)
    fun setLastNotifiedSmsId(id: Int) {
        prefs.edit().putInt("last_sms_id", id).apply()
    }

    fun loadContacts(): MutableList<ContactItem> {
        val raw = prefs.getString("contacts_json", null)
        if (raw == null) {
            val defaults = mutableListOf(
                ContactItem("c1", "Secondary Phone", "1002", "LAN SIP Extension 1002", "ODU"),
                ContactItem("c2", "Computer Softphone", "1003", "LAN SIP Extension 1003", "ODU"),
                ContactItem("c3", "ODU Audio Echo Test", "600", "Verify 2-way RTP audio", "ODU"),
                ContactItem("c4", "ODU 1kHz Test Tone", "601", "Verify incoming RTP tone", "ODU")
            )
            saveContacts(defaults)
            return defaults
        }
        val arr = JSONArray(raw)
        val out = mutableListOf<ContactItem>()
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            out.add(
                ContactItem(
                    id = o.optString("id", UUID.randomUUID().toString()),
                    name = o.optString("name", ""),
                    number = o.optString("number", ""),
                    notes = o.optString("notes", ""),
                    source = o.optString("source", "ODU")
                )
            )
        }
        return out
    }

    fun loadPhoneContacts(): List<ContactItem> {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            return emptyList()
        }
        val seen = HashSet<String>()
        val list = mutableListOf<ContactItem>()
        runCatching {
            context.contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone._ID,
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                ),
                null,
                null,
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME + " ASC"
            )?.use { cur ->
                val idxId = cur.getColumnIndex(ContactsContract.CommonDataKinds.Phone._ID)
                val idxName = cur.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val idxNum = cur.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (cur.moveToNext() && list.size < 400) {
                    val name = cur.getString(idxName)?.trim().orEmpty()
                    val num = cur.getString(idxNum)?.replace(Regex("[\\s\\-().]"), "").orEmpty()
                    val id = cur.getString(idxId).orEmpty()
                    if (num.isNotEmpty() && seen.add("$name|$num")) {
                        list.add(ContactItem("sys_$id", name.ifEmpty { num }, num, "Device contact", "Phone"))
                    }
                }
            }
        }
        return list
    }

    fun saveContacts(list: List<ContactItem>) {
        val arr = JSONArray()
        for (c in list.filter { it.source != "Phone" }) {
            arr.put(JSONObject().apply {
                put("id", c.id)
                put("name", c.name)
                put("number", c.number)
                put("notes", c.notes)
                put("source", c.source)
            })
        }
        prefs.edit().putString("contacts_json", arr.toString()).apply()
    }

    fun resolveName(number: String): String {
        val clean = number.replace(Regex("[\\s\\-().]"), "").trim()
        loadContacts().firstOrNull {
            it.number.replace(Regex("[\\s\\-().]"), "").trim() == clean
        }?.let { return it.name }
        loadPhoneContacts().firstOrNull {
            it.number == clean || (clean.length >= 10 && it.number.endsWith(clean.takeLast(10)))
        }?.let { return it.name }
        return number.trim()
    }

    fun loadHistory(): MutableList<CallHistoryItem> {
        val raw = prefs.getString("call_history_json", "[]") ?: "[]"
        val arr = JSONArray(raw)
        val out = mutableListOf<CallHistoryItem>()
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            val dir = runCatching { CallDirection.valueOf(o.optString("direction", "OUTGOING")) }
                .getOrDefault(CallDirection.OUTGOING)
            out.add(
                CallHistoryItem(
                    id = o.optString("id"),
                    peer = o.optString("peer"),
                    name = o.optString("name"),
                    direction = dir,
                    timestampMs = o.optLong("timestamp_ms", 0L),
                    durationSec = o.optInt("duration_sec", 0),
                    status = o.optString("status", "")
                )
            )
        }
        return out
    }

    fun addHistory(item: CallHistoryItem) {
        val list = loadHistory()
        list.add(0, item)
        if (list.size > 200) list.subList(200, list.size).clear()
        saveHistory(list)
    }

    fun saveHistory(list: List<CallHistoryItem>) {
        val arr = JSONArray()
        for (h in list) {
            arr.put(JSONObject().apply {
                put("id", h.id)
                put("peer", h.peer)
                put("name", h.name)
                put("direction", h.direction.name)
                put("timestamp_ms", h.timestampMs)
                put("duration_sec", h.durationSec)
                put("status", h.status)
            })
        }
        prefs.edit().putString("call_history_json", arr.toString()).apply()
    }
}
