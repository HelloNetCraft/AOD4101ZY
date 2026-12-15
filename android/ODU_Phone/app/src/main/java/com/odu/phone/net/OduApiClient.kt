package com.odu.phone.net

import com.odu.phone.data.OduConfig
import com.odu.phone.data.SmsConversation
import com.odu.phone.data.SmsMessage
import com.odu.phone.data.SmsStatusInfo
import com.odu.phone.data.VoipStatusInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.net.URLEncoder
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

class OduApiClient {
    private val jsonType = "application/json; charset=utf-8".toMediaType()

    private val httpClient: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(4, TimeUnit.SECONDS)
        .readTimeout(12, TimeUnit.SECONDS)
        .build()

    private val httpsClient: OkHttpClient by lazy {
        val tm = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
            override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
            override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
        }
        val ctx = SSLContext.getInstance("TLS").apply {
            init(null, arrayOf<TrustManager>(tm), SecureRandom())
        }
        OkHttpClient.Builder()
            .sslSocketFactory(ctx.socketFactory, tm)
            .hostnameVerifier { _, _ -> true }
            .connectTimeout(4, TimeUnit.SECONDS)
            .readTimeout(12, TimeUnit.SECONDS)
            .build()
    }

    private fun baseUrl(cfg: OduConfig): String {
        val scheme = if (cfg.useHttpsApi) "https" else "http"
        return "$scheme://${cfg.host.trim()}/api"
    }

    private fun clientFor(cfg: OduConfig) = if (cfg.useHttpsApi) httpsClient else httpClient

    private suspend fun requestJson(
        cfg: OduConfig,
        method: String,
        path: String,
        bodyJson: JSONObject? = null
    ): JSONObject = withContext(Dispatchers.IO) {
        if (cfg.apiToken.isBlank()) {
            throw IllegalStateException("ODU API token not configured in Settings")
        }
        val reqBuilder = Request.Builder()
            .url(baseUrl(cfg) + path)
            .header("Authorization", "Bearer ${cfg.apiToken.trim()}")
        when (method) {
            "GET" -> reqBuilder.get()
            "DELETE" -> reqBuilder.delete()
            "POST" -> reqBuilder.post((bodyJson?.toString() ?: "{}").toRequestBody(jsonType))
            else -> throw IllegalArgumentException("Unsupported method $method")
        }
        clientFor(cfg).newCall(reqBuilder.build()).execute().use { resp ->
            val raw = resp.body?.string().orEmpty()
            val obj = runCatching { JSONObject(raw) }.getOrNull()
            if (!resp.isSuccessful) {
                val msg = obj?.optString("reason")?.ifEmpty { null }
                    ?: obj?.optString("error")?.ifEmpty { null }
                    ?: "HTTP ${resp.code}"
                throw RuntimeException(msg)
            }
            obj ?: JSONObject()
        }
    }

    suspend fun getSmsStatus(cfg: OduConfig): SmsStatusInfo {
        val j = requestJson(cfg, "GET", "/sms/status")
        val c = j.optJSONObject("counts") ?: JSONObject()
        return SmsStatusInfo(
            ready = j.optBoolean("ready", false),
            smsc = j.optString("smsc", ""),
            total = c.optInt("total", 0),
            inbox = c.optInt("inbox", 0),
            sent = c.optInt("sent", 0),
            unread = c.optInt("unread", 0)
        )
    }

    suspend fun getVoipStatus(cfg: OduConfig): VoipStatusInfo {
        val j = requestJson(cfg, "GET", "/voip/status")
        val bArr = j.optJSONArray("cellular_voice_blockers")
        val blockers = mutableListOf<String>()
        if (bArr != null) {
            for (i in 0 until bArr.length()) blockers.add(bArr.optString(i))
        }
        return VoipStatusInfo(
            running = j.optBoolean("running", false),
            server = j.optString("server", cfg.host),
            sipPort = j.optInt("sip_port", 5060),
            cellularVoiceSupported = j.optBoolean("cellular_voice_supported", false),
            cellularVoiceReason = j.optString("cellular_voice_reason", ""),
            blockers = blockers
        )
    }

    suspend fun checkDialRoute(cfg: OduConfig, target: String): Pair<Boolean, String> {
        return runCatching {
            val j = requestJson(cfg, "POST", "/voip/dial", JSONObject().apply { put("to", target) })
            true to j.optString("note", "OK")
        }.getOrElse { ex ->
            false to (ex.message ?: "Dial route rejected")
        }
    }

    suspend fun getConversations(cfg: OduConfig): List<SmsConversation> {
        val j = requestJson(cfg, "GET", "/sms/conversations")
        val arr = j.optJSONArray("conversations") ?: return emptyList()
        val out = mutableListOf<SmsConversation>()
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            out.add(
                SmsConversation(
                    peer = o.optString("peer"),
                    lastId = o.optInt("last_id"),
                    lastDirection = o.optString("last_direction"),
                    lastBody = o.optString("last_body"),
                    timestampSec = o.optLong("timestamp"),
                    status = o.optString("status"),
                    messageCount = o.optInt("message_count"),
                    unreadCount = o.optInt("unread_count")
                )
            )
        }
        return out
    }

    suspend fun getMessages(
        cfg: OduConfig,
        peer: String? = null,
        direction: String? = null,
        query: String? = null
    ): List<SmsMessage> {
        val params = mutableListOf("limit=200")
        if (!peer.isNullOrBlank()) params.add("peer=${URLEncoder.encode(peer, "UTF-8")}")
        if (!direction.isNullOrBlank()) params.add("direction=${URLEncoder.encode(direction, "UTF-8")}")
        if (!query.isNullOrBlank()) params.add("q=${URLEncoder.encode(query, "UTF-8")}")
        val j = requestJson(cfg, "GET", "/sms/messages?" + params.joinToString("&"))
        val arr = j.optJSONArray("messages") ?: return emptyList()
        val out = mutableListOf<SmsMessage>()
        for (i in 0 until arr.length()) {
            out.add(parseMessage(arr.getJSONObject(i)))
        }
        return out
    }

    suspend fun markConversationRead(cfg: OduConfig, peer: String) {
        val enc = URLEncoder.encode(peer, "UTF-8").replace("+", "%20")
        requestJson(cfg, "POST", "/sms/conversations/$enc/read")
    }

    suspend fun sendSms(cfg: OduConfig, to: String, text: String): SmsMessage {
        val body = JSONObject().apply {
            put("to", to)
            put("text", text)
        }
        val j = requestJson(cfg, "POST", "/sms/send", body)
        return parseMessage(j.getJSONObject("message"))
    }

    suspend fun deleteMessage(cfg: OduConfig, id: Int) {
        requestJson(cfg, "DELETE", "/sms/messages/$id")
    }

    suspend fun getRemoteCdrCalls(cfg: OduConfig): List<JSONObject> {
        val j = requestJson(cfg, "GET", "/voip/calls?limit=50")
        val arr = j.optJSONArray("calls") ?: return emptyList()
        return (0 until arr.length()).map { arr.getJSONObject(it) }
    }

    private fun parseMessage(o: JSONObject): SmsMessage = SmsMessage(
        id = o.optInt("id"),
        direction = o.optString("direction"),
        peer = o.optString("peer"),
        body = o.optString("body"),
        encoding = o.optString("encoding"),
        timestampSec = o.optLong("timestamp"),
        status = o.optString("status"),
        isRead = o.optBoolean("is_read", false),
        errorMsg = o.optString("error_msg", "")
    )
}
