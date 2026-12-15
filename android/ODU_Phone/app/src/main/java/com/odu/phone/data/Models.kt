package com.odu.phone.data

data class OduConfig(
    val host: String = "192.168.0.1",
    val sipPort: Int = 5060,
    val extension: String = "1001",
    val sipPassword: String = "",
    val apiToken: String = "",
    val useHttpsApi: Boolean = false
)

data class ContactItem(
    val id: String,
    val name: String,
    val number: String,
    val notes: String = "",
    val source: String = "ODU" // "ODU" or "Phone"
)

enum class CallDirection { INCOMING, OUTGOING, MISSED }

data class CallHistoryItem(
    val id: String,
    val peer: String,
    val name: String,
    val direction: CallDirection,
    val timestampMs: Long,
    val durationSec: Int,
    val status: String
)

data class SmsConversation(
    val peer: String,
    val lastId: Int,
    val lastDirection: String,
    val lastBody: String,
    val timestampSec: Long,
    val status: String,
    val messageCount: Int,
    val unreadCount: Int
)

data class SmsMessage(
    val id: Int,
    val direction: String,
    val peer: String,
    val body: String,
    val encoding: String,
    val timestampSec: Long,
    val status: String,
    val isRead: Boolean,
    val errorMsg: String = ""
)

data class SmsStatusInfo(
    val ready: Boolean,
    val smsc: String,
    val total: Int,
    val inbox: Int,
    val sent: Int,
    val unread: Int
)

data class VoipStatusInfo(
    val running: Boolean,
    val server: String,
    val sipPort: Int,
    val cellularVoiceSupported: Boolean,
    val cellularVoiceReason: String,
    val blockers: List<String> = emptyList()
)
