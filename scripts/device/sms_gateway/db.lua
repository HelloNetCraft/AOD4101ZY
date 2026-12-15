-- SQLite3 persistent store for ODU SMS Gateway (/etc/odu_sms/sms.db)
-- Uses hex-encoding / CAST(X'...' AS TEXT) for 100% safe UTF-8, emojis, quotes, and newlines

local luci_json = require("luci.jsonc")
local nixio = require("nixio")

local M = {}
M.DB_DIR = "/etc/odu_sms"
M.DB_PATH = "/etc/odu_sms/sms.db"
M.TOKEN_PATH = "/etc/odu_sms/api_token"
M.LOCK_PATH = "/tmp/.odu_sms_db.lock"

local function str_to_hex(s)
  s = tostring(s or "")
  local t = {}
  for i = 1, #s do
    t[i] = string.format("%02X", s:byte(i))
  end
  return table.concat(t)
end

local function hex_to_str(h)
  if not h or h == "" then return "" end
  return (h:gsub("%x%x", function(cc) return string.char(tonumber(cc, 16)) end))
end

local function sql_text(s)
  return "CAST(X'" .. str_to_hex(s) .. "' AS TEXT)"
end

local function with_lock(fn)
  local fd = nixio.open(M.LOCK_PATH, nixio.open_flags("creat", "rdwr"), "600")
  if fd then fd:lock("lock") end
  local ok, a, b = pcall(fn)
  if fd then
    fd:lock("ulock")
    fd:close()
  end
  if not ok then error(a) end
  return a, b
end

local function run_sql(sql, expect_rows)
  return with_lock(function()
    local tmp = string.format("/tmp/.sms_sql_%d_%d", nixio.getpid(), math.floor(os.clock() * 10000))
    local f = assert(io.open(tmp, "wb"))
    f:write(sql)
    f:write("\n")
    f:close()
    local cmd = string.format("sqlite3 -cmd '.timeout 5000' -separator '|' %s < %s 2>/tmp/.sms_sql.err", M.DB_PATH, tmp)
    local p = assert(io.popen(cmd, "r"))
    local out = p:read("*a") or ""
    p:close()
    os.remove(tmp)
    if not expect_rows then return out end
    local rows = {}
    for line in out:gmatch("[^\r\n]+") do
      local cols = {}
      local pos = 1
      while true do
        local sep = line:find("|", pos, true)
        if not sep then
          cols[#cols + 1] = line:sub(pos)
          break
        end
        cols[#cols + 1] = line:sub(pos, sep - 1)
        pos = sep + 1
      end
      rows[#rows + 1] = cols
    end
    return rows
  end)
end

function M.init()
  os.execute("mkdir -p " .. M.DB_DIR .. " && chmod 700 " .. M.DB_DIR)
  run_sql([[
    CREATE TABLE IF NOT EXISTS messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      msg_uuid TEXT UNIQUE,
      direction TEXT NOT NULL CHECK(direction IN ('in','out')),
      peer TEXT NOT NULL,
      body TEXT NOT NULL,
      encoding TEXT DEFAULT 'gsm7',
      timestamp INTEGER NOT NULL,
      smsc_ts TEXT DEFAULT '',
      status TEXT NOT NULL DEFAULT 'received',
      is_read INTEGER NOT NULL DEFAULT 0,
      mr TEXT DEFAULT '',
      parts_total INTEGER NOT NULL DEFAULT 1,
      error_msg TEXT DEFAULT ''
    );
    CREATE INDEX IF NOT EXISTS idx_messages_peer_ts ON messages(peer, timestamp DESC);
    CREATE INDEX IF NOT EXISTS idx_messages_ts ON messages(timestamp DESC, id DESC);
    CREATE TABLE IF NOT EXISTS multipart_rx (
      key TEXT NOT NULL,
      seq INTEGER NOT NULL,
      total INTEGER NOT NULL,
      sender TEXT NOT NULL,
      encoding TEXT NOT NULL,
      timestamp INTEGER NOT NULL,
      smsc_ts TEXT NOT NULL,
      body TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      PRIMARY KEY (key, seq)
    );
  ]], false)
  run_sql("PRAGMA journal_mode=WAL;", false)
  os.execute("chmod 600 " .. M.DB_PATH .. "* 2>/dev/null || true")
  M.ensure_token()
end

function M.ensure_token()
  local f = io.open(M.TOKEN_PATH, "r")
  if f then
    local tok = (f:read("*a") or ""):gsub("%s+", "")
    f:close()
    if #tok >= 24 then return tok end
  end
  return M.rotate_token()
end

function M.rotate_token()
  local p = io.popen("openssl rand -hex 24 2>/dev/null")
  local tok = p and (p:read("*a") or ""):gsub("%s+", "") or ""
  if p then p:close() end
  if #tok < 24 then
    tok = string.format("%08x%08x%08x", os.time(), nixio.getpid(), math.random(1, 0x7FFFFFFF))
  end
  local f = assert(io.open(M.TOKEN_PATH, "w"))
  f:write(tok .. "\n")
  f:close()
  os.execute("chmod 600 " .. M.TOKEN_PATH)
  return tok
end

function M.normalize_peer(num)
  num = tostring(num or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if num:match("^[+]?[0-9][0-9 %-%(%)%.]*$") then
    return num:gsub("[ %-%(%)%.]", "")
  end
  return num
end

function M.insert_incoming(uuid, sender, body, encoding, ts, smsc_ts, parts_total)
  local peer = M.normalize_peer(sender)
  local sql = string.format([[
    INSERT OR IGNORE INTO messages
      (msg_uuid, direction, peer, body, encoding, timestamp, smsc_ts, status, is_read, parts_total)
    VALUES (%s, 'in', %s, %s, %s, %d, %s, 'received', 0, %d);
    SELECT changes();
  ]], sql_text(uuid), sql_text(peer), sql_text(body), sql_text(encoding or "gsm7"),
      tonumber(ts) or os.time(), sql_text(smsc_ts or ""), tonumber(parts_total) or 1)
  local rows = run_sql(sql, true)
  return rows[1] and tonumber(rows[1][1]) == 1
end

function M.add_multipart_segment(sender, ref, seq, total, body, encoding, ts, smsc_ts)
  local peer = M.normalize_peer(sender)
  local key = peer .. ":" .. tostring(ref) .. ":" .. tostring(total)
  local now = os.time()
  local sql = string.format([[
    INSERT OR REPLACE INTO multipart_rx (key, seq, total, sender, encoding, timestamp, smsc_ts, body, created_at)
    VALUES (%s, %d, %d, %s, %s, %d, %s, %s, %d);
    SELECT seq, hex(body) FROM multipart_rx WHERE key=%s ORDER BY seq ASC;
  ]], sql_text(key), seq, total, sql_text(peer), sql_text(encoding or "gsm7"),
      tonumber(ts) or now, sql_text(smsc_ts or ""), sql_text(body), now, sql_text(key))
  local rows = run_sql(sql, true)
  if #rows >= total then
    local parts = {}
    for _, r in ipairs(rows) do
      parts[#parts + 1] = hex_to_str(r[2])
    end
    local full_body = table.concat(parts)
    run_sql("DELETE FROM multipart_rx WHERE key=" .. sql_text(key) .. ";", false)
    local uuid = string.format("in:%s:%s:%s:%d", peer, tostring(ref), tostring(total), tonumber(ts) or now)
    M.insert_incoming(uuid, peer, full_body, encoding, ts, smsc_ts, total)
    return true
  end
  return false
end

function M.flush_stale_multipart(max_age_s)
  local cutoff = os.time() - (max_age_s or 120)
  local keys = run_sql(string.format("SELECT DISTINCT hex(key), total, hex(sender), hex(encoding), MIN(timestamp), hex(smsc_ts) FROM multipart_rx WHERE created_at <= %d GROUP BY key;", cutoff), true)
  for _, kr in ipairs(keys) do
    local k = hex_to_str(kr[1])
    local total = tonumber(kr[2]) or 1
    local sender = hex_to_str(kr[3])
    local enc = hex_to_str(kr[4])
    local ts = tonumber(kr[5]) or os.time()
    local smsc_ts = hex_to_str(kr[6])
    local segs = run_sql("SELECT seq, hex(body) FROM multipart_rx WHERE key=" .. sql_text(k) .. " ORDER BY seq ASC;", true)
    local parts = {}
    for _, s in ipairs(segs) do parts[#parts + 1] = hex_to_str(s[2]) end
    local uuid = string.format("in_partial:%s:%d", k, ts)
    M.insert_incoming(uuid, sender, table.concat(parts), enc, ts, smsc_ts, total)
    run_sql("DELETE FROM multipart_rx WHERE key=" .. sql_text(k) .. ";", false)
  end
end

function M.queue_outgoing(recipient, body)
  local peer = M.normalize_peer(recipient)
  local now = os.time()
  math.randomseed((now % 100000) * 10000 + (nixio.getpid() % 10000))
  local uuid = string.format("out:%d:%d:%d:%s", now, nixio.getpid(), math.random(100000, 999999), str_to_hex(peer))
  local sql = string.format([[
    INSERT INTO messages (msg_uuid, direction, peer, body, encoding, timestamp, status, is_read)
    VALUES (%s, 'out', %s, %s, 'pending', %d, 'queued', 1);
    SELECT last_insert_rowid();
  ]], sql_text(uuid), sql_text(peer), sql_text(body), now)
  local rows = run_sql(sql, true)
  local rid = rows[1] and tonumber(rows[1][1])
  if not rid or rid <= 0 then return nil end
  return rid
end

function M.get_queued()
  local rows = run_sql("SELECT id, hex(peer), hex(body), timestamp FROM messages WHERE direction='out' AND status='queued' ORDER BY id ASC LIMIT 10;", true)
  local out = {}
  for _, r in ipairs(rows) do
    out[#out + 1] = {
      id = tonumber(r[1]),
      peer = hex_to_str(r[2]),
      body = hex_to_str(r[3]),
      timestamp = tonumber(r[4])
    }
  end
  return out
end

function M.mark_sent(id, ok, mrs, encoding, parts_total, err_msg)
  local st = ok and "sent" or "failed"
  local sql = string.format([[
    UPDATE messages SET status=%s, mr=%s, encoding=%s, parts_total=%d, error_msg=%s, timestamp=%d WHERE id=%d;
  ]], sql_text(st), sql_text(mrs or ""), sql_text(encoding or "gsm7"),
      tonumber(parts_total) or 1, sql_text(err_msg or ""), os.time(), tonumber(id))
  run_sql(sql, false)
end

function M.mark_delivered_by_mr(mr, recipient, delivered)
  local mrs = tostring(mr)
  local peer = M.normalize_peer(recipient)
  local tail = peer:sub(-10)
  local st = delivered and "delivered" or "failed"
  local rows = run_sql("SELECT id, hex(peer), hex(mr) FROM messages WHERE direction='out' AND status='sent' ORDER BY id DESC LIMIT 40;", true)
  for _, r in ipairs(rows) do
    local p = hex_to_str(r[2])
    local rmrs = hex_to_str(r[3])
    if (p == peer or (#tail >= 7 and p:sub(-#tail) == tail)) and ("," .. rmrs .. ","):find("," .. mrs .. ",", 1, true) then
      run_sql(string.format("UPDATE messages SET status=%s WHERE id=%d;", sql_text(st), tonumber(r[1])), false)
      return true
    end
  end
  return false
end

local function row_to_msg(r)
  return {
    id = tonumber(r[1]),
    direction = hex_to_str(r[2]),
    peer = hex_to_str(r[3]),
    body = hex_to_str(r[4]),
    encoding = hex_to_str(r[5]),
    timestamp = tonumber(r[6]),
    smsc_ts = hex_to_str(r[7]),
    status = hex_to_str(r[8]),
    is_read = (tonumber(r[9]) == 1),
    parts_total = tonumber(r[10]) or 1,
    error_msg = hex_to_str(r[11])
  }
end

function M.list_messages(opts)
  opts = opts or {}
  local wheres = {}
  if opts.direction and (opts.direction == "in" or opts.direction == "out") then
    wheres[#wheres + 1] = "direction=" .. sql_text(opts.direction)
  end
  if opts.peer and opts.peer ~= "" then
    wheres[#wheres + 1] = "peer=" .. sql_text(M.normalize_peer(opts.peer))
  end
  if opts.unread == "1" or opts.unread == true then
    wheres[#wheres + 1] = "is_read=0 AND direction='in'"
  end
  if opts.q and opts.q ~= "" then
    local pat = "%" .. opts.q .. "%"
    wheres[#wheres + 1] = string.format("(peer LIKE %s OR body LIKE %s)", sql_text(pat), sql_text(pat))
  end
  local wsql = (#wheres > 0) and ("WHERE " .. table.concat(wheres, " AND ")) or ""
  local limit = math.min(math.max(tonumber(opts.limit) or 100, 1), 500)
  local offset = math.max(tonumber(opts.offset) or 0, 0)
  local sql = string.format([[
    SELECT id, hex(direction), hex(peer), hex(body), hex(encoding), timestamp, hex(smsc_ts), hex(status), is_read, parts_total, hex(error_msg)
    FROM messages %s ORDER BY timestamp DESC, id DESC LIMIT %d OFFSET %d;
  ]], wsql, limit, offset)
  local rows = run_sql(sql, true)
  local list = {}
  for _, r in ipairs(rows) do list[#list + 1] = row_to_msg(r) end
  return list
end

function M.get_message(id)
  local sql = string.format([[
    SELECT id, hex(direction), hex(peer), hex(body), hex(encoding), timestamp, hex(smsc_ts), hex(status), is_read, parts_total, hex(error_msg)
    FROM messages WHERE id=%d LIMIT 1;
  ]], tonumber(id) or -1)
  local rows = run_sql(sql, true)
  if not rows[1] then return nil end
  return row_to_msg(rows[1])
end

function M.list_conversations()
  local sql = [[
    SELECT hex(m.peer), m.id, hex(m.direction), hex(m.body), m.timestamp, hex(m.status),
           (SELECT COUNT(*) FROM messages c WHERE c.peer=m.peer),
           (SELECT COUNT(*) FROM messages u WHERE u.peer=m.peer AND u.direction='in' AND u.is_read=0)
    FROM messages m
    WHERE m.id = (SELECT m2.id FROM messages m2 WHERE m2.peer=m.peer ORDER BY m2.timestamp DESC, m2.id DESC LIMIT 1)
    ORDER BY m.timestamp DESC, m.id DESC LIMIT 200;
  ]]
  local rows = run_sql(sql, true)
  local convs = {}
  for _, r in ipairs(rows) do
    convs[#convs + 1] = {
      peer = hex_to_str(r[1]),
      last_id = tonumber(r[2]),
      last_direction = hex_to_str(r[3]),
      last_body = hex_to_str(r[4]),
      timestamp = tonumber(r[5]),
      status = hex_to_str(r[6]),
      message_count = tonumber(r[7]) or 0,
      unread_count = tonumber(r[8]) or 0
    }
  end
  return convs
end

function M.mark_read_id(id)
  run_sql(string.format("UPDATE messages SET is_read=1 WHERE id=%d;", tonumber(id) or -1), false)
end

function M.mark_read_peer(peer)
  run_sql("UPDATE messages SET is_read=1 WHERE direction='in' AND peer=" .. sql_text(M.normalize_peer(peer)) .. ";", false)
end

function M.delete_message(id)
  local rows = run_sql(string.format("DELETE FROM messages WHERE id=%d; SELECT changes();", tonumber(id) or -1), true)
  return rows[1] and tonumber(rows[1][1]) > 0
end

function M.counts()
  local rows = run_sql([[
    SELECT COUNT(*),
           SUM(CASE WHEN direction='in' THEN 1 ELSE 0 END),
           SUM(CASE WHEN direction='out' THEN 1 ELSE 0 END),
           SUM(CASE WHEN direction='in' AND is_read=0 THEN 1 ELSE 0 END)
    FROM messages;
  ]], true)
  local r = rows[1] or {}
  return {
    total = tonumber(r[1]) or 0,
    inbox = tonumber(r[2]) or 0,
    sent = tonumber(r[3]) or 0,
    unread = tonumber(r[4]) or 0
  }
end

return M
