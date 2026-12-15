#!/usr/bin/lua
-- Authenticated Local HTTP CGI API for ODU SMS Gateway (/api/sms/*)
-- Invoked via /www/cgi-bin/api (and uhttpd error_page '/cgi-bin/api' for /api/* paths)

package.path = "/usr/lib/lua/?.lua;/usr/lib/lua/?/init.lua;" .. package.path

local luci_json = require("luci.jsonc")
local su = require("socket.unix")
local nixio = require("nixio")
local ubus = require("ubus")
local db = require("odu_sms.db")

local TRIG_SOCK_PATH = "/var/run/odu_smsd.sock"
local STATUS_PATH = "/tmp/odu_sms_status.json"

local function json_resp(code, status_text, tbl)
  local body = luci_json.stringify(tbl)
  io.write("Status: " .. tostring(code) .. " " .. status_text .. "\r\n")
  io.write("Content-Type: application/json; charset=utf-8\r\n")
  io.write("Cache-Control: no-store\r\n")
  io.write("Access-Control-Allow-Origin: *\r\n")
  io.write("Access-Control-Allow-Headers: Authorization, X-API-Key, X-LuCI-Session, Content-Type\r\n")
  io.write("Access-Control-Allow-Methods: GET, POST, DELETE, OPTIONS\r\n")
  io.write("Content-Length: " .. tostring(#body) .. "\r\n\r\n")
  io.write(body)
  io.flush()
end

local function is_local_ip(ip)
  if not ip or ip == "" then return false end
  ip = ip:gsub("^::ffff:", "")
  if ip == "127.0.0.1" or ip == "::1" then return true end
  if ip:match("^192%.168%.") or ip:match("^10%.") then return true end
  local o2 = tonumber(ip:match("^172%.(%d+)%."))
  if o2 and o2 >= 16 and o2 <= 31 then return true end
  if ip:match("^fe80:") or ip:match("^fd") or ip:match("^fc") then return true end
  return false
end

local function const_eq(a, b)
  if not a or not b or #a ~= #b or #a == 0 then return false end
  local diff = 0
  for i = 1, #a do
    if a:byte(i) ~= b:byte(i) then diff = 1 end
  end
  return diff == 0
end

local function check_auth()
  local auth = os.getenv("HTTP_AUTHORIZATION") or ""
  local xkey = os.getenv("HTTP_X_API_KEY") or ""
  local token_hdr = auth:match("^[Bb]earer%s+(.+)$") or xkey
  local expected = db.ensure_token()
  if token_hdr and const_eq(token_hdr:gsub("%s+", ""), expected) then
    return true, "token"
  end

  local candidates = {}
  local luci_auth = auth:match("^[Ll][Uu][Cc][Ii]%s+([0-9a-fA-F]+)$")
  if luci_auth and not luci_auth:match("^0+$") then
    candidates[#candidates + 1] = luci_auth
  end
  local hdr_sid = os.getenv("HTTP_X_LUCI_SESSION") or ""
  if hdr_sid:match("^[0-9a-fA-F]+$") and not hdr_sid:match("^0+$") then
    candidates[#candidates + 1] = hdr_sid
  end
  local cookie = os.getenv("HTTP_COOKIE") or ""
  for sid in cookie:gmatch("sysauth[^=]*=([0-9a-fA-F]+)") do
    if not sid:match("^0+$") then
      candidates[#candidates + 1] = sid
    end
  end
  if #candidates > 0 then
    local conn = ubus.connect()
    if conn then
      for _, sid in ipairs(candidates) do
        for _, acl_obj in ipairs({ "luci-app-odu-sms", "luci-app-bandmanager" }) do
          local acc = conn:call("session", "access", {
            ubus_rpc_session = sid,
            scope = "access-group",
            object = acl_obj,
            ["function"] = "read",
          })
          if acc and acc.access == true then
            conn:close()
            return true, "luci_session"
          end
        end
      end
      conn:close()
    end
  end
  return false, nil
end

local function read_body()
  local len = tonumber(os.getenv("CONTENT_LENGTH")) or 0
  if len <= 0 or len > 65536 then return "" end
  return io.stdin:read(len) or ""
end

local function parse_query(qs)
  local q = {}
  if not qs then return q end
  for pair in qs:gmatch("[^&]+") do
    local k, v = pair:match("^([^=]+)=?(.*)$")
    if k then
      local function dec(s)
        return (s:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
      end
      q[dec(k)] = dec(v or "")
    end
  end
  return q
end

local function poke_smsd()
  local u = su()
  if not u then return end
  u:settimeout(0.5)
  if u:connect(TRIG_SOCK_PATH) then
    pcall(function() u:send("1\n") end)
  end
  pcall(function() u:close() end)
end

local function read_daemon_status()
  local f = io.open(STATUS_PATH, "r")
  if not f then return { connected = false, ready = false, counts = db.counts() } end
  local raw = f:read("*a")
  f:close()
  local parsed = luci_json.parse(raw or "{}") or {}
  parsed.counts = db.counts()
  return parsed
end

local function main()
  local req_uri = os.getenv("REQUEST_URI") or os.getenv("REDIRECT_URL") or ""
  local path_only = req_uri:match("^([^?]+)") or ""
  local path = path_only:match("^/api(.*)$") or path_only:match("^/cgi%-bin/api(.*)$") or ""

  -- Non-/api 404 fallback when invoked as uhttpd error_page
  if path == "" and not path_only:match("^/api") and not path_only:match("^/cgi%-bin/api") then
    io.write("Status: 404 Not Found\r\nContent-Type: text/plain\r\n\r\nNot Found\n")
    return
  end

  db.init()
  local method = (os.getenv("REQUEST_METHOD") or "GET"):upper()
  if method == "OPTIONS" then
    return json_resp(200, "OK", { ok = true })
  end

  if not is_local_ip(os.getenv("REMOTE_ADDR")) then
    return json_resp(403, "Forbidden", { error = "LAN access only" })
  end

  local authed, auth_mode = check_auth()
  if not authed then
    return json_resp(401, "Unauthorized", { error = "Authentication required (Bearer token or LuCI session)" })
  end

  path = path:gsub("/+$", "")
  local qs = os.getenv("QUERY_STRING")
  if (not qs or qs == "") and req_uri:find("?", 1, true) then
    qs = req_uri:match("%?(.*)$")
  end
  local q = parse_query(qs)

  if method == "GET" and path == "/sms/status" then
    local st = read_daemon_status()
    st.ok = true
    return json_resp(200, "OK", st)
  end

  if method == "GET" and path == "/sms/token" then
    return json_resp(200, "OK", { ok = true, token = db.ensure_token(), auth_mode = auth_mode })
  end
  if method == "POST" and path == "/sms/token/rotate" then
    local tok = db.rotate_token()
    return json_resp(200, "OK", { ok = true, token = tok })
  end

  if method == "GET" and path == "/sms/conversations" then
    return json_resp(200, "OK", { ok = true, conversations = db.list_conversations(), counts = db.counts() })
  end

  local conv_peer = path:match("^/sms/conversations/(.+)/read$")
  if method == "POST" and conv_peer then
    local dec_peer = (conv_peer:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
    db.mark_read_peer(dec_peer)
    return json_resp(200, "OK", { ok = true, peer = dec_peer, counts = db.counts() })
  end

  if method == "GET" and path == "/sms/messages" then
    local msgs = db.list_messages(q)
    return json_resp(200, "OK", { ok = true, messages = msgs, counts = db.counts() })
  end

  local get_id = path:match("^/sms/messages/(%d+)$")
  if method == "GET" and get_id then
    local msg = db.get_message(get_id)
    if not msg then return json_resp(404, "Not Found", { error = "Message not found" }) end
    if q.mark_read == "1" and msg.direction == "in" and not msg.is_read then
      db.mark_read_id(msg.id)
      msg.is_read = true
    end
    return json_resp(200, "OK", { ok = true, message = msg })
  end

  local read_id = path:match("^/sms/messages/(%d+)/read$")
  if method == "POST" and read_id then
    db.mark_read_id(read_id)
    return json_resp(200, "OK", { ok = true, counts = db.counts() })
  end

  local del_id = path:match("^/sms/messages/(%d+)$")
  if method == "DELETE" and del_id then
    local deleted = db.delete_message(del_id)
    if not deleted then return json_resp(404, "Not Found", { error = "Message not found" }) end
    return json_resp(200, "OK", { ok = true, deleted_id = tonumber(del_id), counts = db.counts() })
  end

  if method == "POST" and path == "/sms/send" then
    local raw_body = read_body()
    local payload = luci_json.parse(raw_body)
    if type(payload) ~= "table" then
      return json_resp(400, "Bad Request", { error = "Invalid JSON body" })
    end
    local to = tostring(payload.to or payload.recipient or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local text = tostring(payload.text or payload.body or "")
    local clean_num = to:gsub("[ %-%(%)%.]", "")
    if not clean_num:match("^[+]?[0-9][0-9%*#]+$") or #clean_num < 3 or #clean_num > 20 then
      return json_resp(400, "Bad Request", { error = "Invalid recipient phone number" })
    end
    if text == "" or #text > 1600 then
      return json_resp(400, "Bad Request", { error = "Message text must be 1..1600 bytes" })
    end

    local id = db.queue_outgoing(clean_num, text)
    if not id then
      return json_resp(500, "Internal Server Error", { error = "Failed to queue SMS" })
    end
    poke_smsd()

    local msg
    for _ = 1, 15 do
      nixio.nanosleep(0, 300000000)
      msg = db.get_message(id)
      if msg and msg.status ~= "queued" then break end
    end
    local http_code = (msg and msg.status == "failed") and 502 or 200
    local http_txt = (http_code == 200) and "OK" or "Bad Gateway"
    return json_resp(http_code, http_txt, { ok = (http_code == 200), message = msg })
  end


  if method == "GET" and path == "/voip/status" then
    local meta_f = io.open("/etc/odu_sms/voip_accounts.json", "r")
    if not meta_f then
      return json_resp(200, "OK", {
        ok = true,
        installed = false,
        running = false,
        server = "192.168.0.1",
        sip_port = 5060,
        transport = "UDP/TCP",
        rtp_range = "10000-10100",
        cellular_voice_supported = false,
        cellular_voice_reason = "Optional LAN VoIP PBX not installed (--with-voip). Cellular PSTN voice is NOT AVAILABLE on NR7002/AOD4101ZYR hardware.",
        extensions = {}
      })
    end
    local meta = luci_json.parse(meta_f:read("*a") or "{}") or {}
    meta_f:close()
    local running = (os.execute("[ -S /var/run/asterisk/asterisk.ctl ] >/dev/null 2>&1") == 0)
    local p_ep = running and io.popen("asterisk -rx 'pjsip show endpoints' 2>/dev/null") or nil
    local ep_out = p_ep and (p_ep:read("*a") or "") or ""
    if p_ep then p_ep:close() end
    local exts = {}
    for _, e in ipairs(meta.extensions or {}) do
      local pat = "Endpoint:%s+" .. tostring(e.ext) .. "/[^\n]*"
      local line = ep_out:match(pat) or ""
      local online = line:find("Not in use") ~= nil or line:find("In use") ~= nil
      local item = {
        ext = e.ext,
        label = e.label,
        online = online,
        state = online and "Registered" or "Offline"
      }
      if q.include_secrets == "1" then
        item.password = e.password
      end
      exts[#exts + 1] = item
    end
    return json_resp(200, "OK", {
      ok = true,
      installed = true,
      running = running,
      server = meta.server or "192.168.0.1",
      sip_port = meta.sip_port or 5060,
      transport = meta.transport or "UDP/TCP",
      rtp_range = meta.rtp_range or "10000-10100",
      cellular_voice_supported = false,
      cellular_voice_reason = meta.cellular_voice_reason or "Cellular PSTN voice is NOT AVAILABLE on NR7002/AOD4101ZYR hardware.",
      extensions = exts
    })
  end

  if method == "GET" and path == "/voip/calls" then
    local lim = tonumber(q.limit) or 50
    if lim < 1 or lim > 200 then lim = 50 end
    local f = io.open("/var/log/asterisk/cdr-csv/Master.csv", "r")
    local lines = {}
    if f then
      for line in f:lines() do
        lines[#lines + 1] = line
      end
      f:close()
    end
    local calls = {}
    for i = #lines, math.max(1, #lines - lim + 1), -1 do
      local cols = {}
      for val in lines[i]:gmatch('"([^"]*)"') do
        cols[#cols + 1] = val
      end
      if #cols >= 12 then
        calls[#calls + 1] = {
          src = cols[2] or "",
          dst = cols[3] or "",
          start = cols[10] or "",
          duration = tonumber(cols[13] or cols[12] or 0) or 0,
          disposition = cols[15] or cols[14] or ""
        }
      end
    end
    return json_resp(200, "OK", { ok = true, calls = calls })
  end

  if method == "POST" and path == "/voip/dial" then
    return json_resp(501, "Not Implemented", {
      ok = false,
      cellular_voice_supported = false,
      error = "Cellular PSTN calling is NOT AVAILABLE on Zyxel NR7002 / AOD4101ZYR (RG500L-ARS +CAVIMS: 0, no ALSA/PCM audio path). Use local SIP extensions 1001-1003, 600, or 601."
    })
  end

  return json_resp(404, "Not Found", { error = "Unknown endpoint: " .. path })
end

local ok, err = pcall(main)
if not ok then
  io.write("Status: 500 Internal Server Error\r\nContent-Type: application/json\r\n\r\n")
  io.write(luci_json.stringify({ error = tostring(err) }))
end
