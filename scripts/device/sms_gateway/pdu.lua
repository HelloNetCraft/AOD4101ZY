-- Pure Lua 5.1 GSM 03.38 / UCS-2 / UDH Multipart SMS PDU Codec
-- Uses OpenWrt nixio.bit (no external dependencies)

local bit = require("nixio").bit
local band, bor, lshift, rshift = bit.band, bit.bor, bit.lshift, bit.rshift

local M = {}

local GSM7_BASIC = {
  [0]="@",[1]="£",[2]="$",[3]="¥",[4]="è",[5]="é",[6]="ù",[7]="ì",
  [8]="ò",[9]="Ç",[10]="\n",[11]="Ø",[12]="ø",[13]="\r",[14]="Å",[15]="å",
  [16]="Δ",[17]="_",[18]="Φ",[19]="Γ",[20]="Λ",[21]="Ω",[22]="Π",[23]="Ψ",
  [24]="Σ",[25]="Θ",[26]="Ξ",[27]="\27",[28]="Æ",[29]="æ",[30]="ß",[31]="É",
  [32]=" ",[33]="!",[34]='"',[35]="#",[36]="¤",[37]="%",[38]="&",[39]="'",
  [40]="(",[41]=")",[42]="*",[43]="+",[44]=",",[45]="-",[46]=".",[47]="/",
  [48]="0",[49]="1",[50]="2",[51]="3",[52]="4",[53]="5",[54]="6",[55]="7",
  [56]="8",[57]="9",[58]=":",[59]=";",[60]="<",[61]="=",[62]=">",[63]="?",
  [64]="¡",[65]="A",[66]="B",[67]="C",[68]="D",[69]="E",[70]="F",[71]="G",
  [72]="H",[73]="I",[74]="J",[75]="K",[76]="L",[77]="M",[78]="N",[79]="O",
  [80]="P",[81]="Q",[82]="R",[83]="S",[84]="T",[85]="U",[86]="V",[87]="W",
  [88]="X",[89]="Y",[90]="Z",[91]="Ä",[92]="Ö",[93]="Ñ",[94]="Ü",[95]="§",
  [96]="¿",[97]="a",[98]="b",[99]="c",[100]="d",[101]="e",[102]="f",[103]="g",
  [104]="h",[105]="i",[106]="j",[107]="k",[108]="l",[109]="m",[110]="n",[111]="o",
  [112]="p",[113]="q",[114]="r",[115]="s",[116]="t",[117]="u",[118]="v",[119]="w",
  [120]="x",[121]="y",[122]="z",[123]="ä",[124]="ö",[125]="ñ",[126]="ü",[127]="à"
}

local GSM7_EXT = {
  [10]="\12",[20]="^",[40]="{",[41]="}",[47]="\\",
  [60]="[",[61]="~",[62]="]",[64]="|",[101]="€"
}

local REV_BASIC, REV_EXT = {}, {}
for k, v in pairs(GSM7_BASIC) do if k ~= 27 then REV_BASIC[v] = k end end
for k, v in pairs(GSM7_EXT) do REV_EXT[v] = k end

local function hex_to_bytes(hex)
  local out = {}
  local clean = (hex or ""):gsub("%s+", "")
  for i = 1, #clean - 1, 2 do
    out[#out + 1] = tonumber(clean:sub(i, i + 1), 16) or 0
  end
  return out
end

local function bytes_to_hex(bytes)
  local t = {}
  for i = 1, #bytes do
    t[i] = string.format("%02X", band(bytes[i], 0xFF))
  end
  return table.concat(t)
end

local function utf8_chars(s)
  local chars = {}
  local i, n = 1, #s
  while i <= n do
    local b1 = s:byte(i)
    local cp, ch
    if b1 < 0x80 then
      cp = b1; ch = s:sub(i, i); i = i + 1
    elseif b1 >= 0xC2 and b1 <= 0xDF and i + 1 <= n then
      local b2 = s:byte(i + 1)
      cp = bor(lshift(band(b1, 0x1F), 6), band(b2, 0x3F))
      ch = s:sub(i, i + 1); i = i + 2
    elseif b1 >= 0xE0 and b1 <= 0xEF and i + 2 <= n then
      local b2, b3 = s:byte(i + 1), s:byte(i + 2)
      cp = bor(lshift(band(b1, 0x0F), 12), bor(lshift(band(b2, 0x3F), 6), band(b3, 0x3F)))
      ch = s:sub(i, i + 2); i = i + 3
    elseif b1 >= 0xF0 and b1 <= 0xF4 and i + 3 <= n then
      local b2, b3, b4 = s:byte(i + 1), s:byte(i + 2), s:byte(i + 3)
      cp = bor(lshift(band(b1, 0x07), 18), bor(lshift(band(b2, 0x3F), 12), bor(lshift(band(b3, 0x3F), 6), band(b4, 0x3F))))
      ch = s:sub(i, i + 3); i = i + 4
    else
      cp = 0xFFFD; ch = "?"; i = i + 1
    end
    chars[#chars + 1] = { cp = cp, ch = ch }
  end
  return chars
end

local function cp_to_utf8(cp)
  if cp < 0x80 then
    return string.char(cp)
  elseif cp < 0x800 then
    return string.char(bor(0xC0, rshift(cp, 6)), bor(0x80, band(cp, 0x3F)))
  elseif cp < 0x10000 then
    return string.char(bor(0xE0, rshift(cp, 12)), bor(0x80, band(rshift(cp, 6), 0x3F)), bor(0x80, band(cp, 0x3F)))
  else
    return string.char(bor(0xF0, rshift(cp, 18)), bor(0x80, band(rshift(cp, 12), 0x3F)), bor(0x80, band(rshift(cp, 6), 0x3F)), bor(0x80, band(cp, 0x3F)))
  end
end

local function to_gsm7_septets(text)
  local septets = {}
  for _, item in ipairs(utf8_chars(text)) do
    local ch = item.ch
    if REV_BASIC[ch] ~= nil then
      septets[#septets + 1] = REV_BASIC[ch]
    elseif REV_EXT[ch] ~= nil then
      septets[#septets + 1] = 27
      septets[#septets + 1] = REV_EXT[ch]
    else
      return nil
    end
  end
  return septets
end

local function pack_gsm7_septets(septets, skip_bits)
  local octets = {}
  local cur_byte, bit_pos = 0, 0
  local function push_bit(b)
    if b ~= 0 then cur_byte = bor(cur_byte, lshift(1, bit_pos)) end
    bit_pos = bit_pos + 1
    if bit_pos == 8 then
      octets[#octets + 1] = cur_byte
      cur_byte, bit_pos = 0, 0
    end
  end
  for _ = 1, (skip_bits or 0) do push_bit(0) end
  for _, s in ipairs(septets) do
    for b = 0, 6 do
      push_bit(band(rshift(s, b), 1))
    end
  end
  if bit_pos > 0 then octets[#octets + 1] = cur_byte end
  return octets
end

local function unpack_gsm7_bytes(bytes, start_idx, total_septets, udh_len_bytes)
  local bits = {}
  for i = start_idx, #bytes do
    local v = bytes[i]
    for b = 0, 7 do
      bits[#bits + 1] = band(rshift(v, b), 1)
    end
  end
  local skip_septets = math.ceil((udh_len_bytes * 8) / 7)
  local start_bit = skip_septets * 7 + 1
  local text_septets = total_septets - skip_septets
  local out = {}
  local esc = false
  for s = 0, text_septets - 1 do
    local b0 = start_bit + s * 7
    if b0 + 6 > #bits then break end
    local val = 0
    for j = 0, 6 do
      if bits[b0 + j] == 1 then val = bor(val, lshift(1, j)) end
    end
    if esc then
      out[#out + 1] = GSM7_EXT[val] or GSM7_BASIC[val] or ""
      esc = false
    elseif val == 27 then
      esc = true
    else
      out[#out + 1] = GSM7_BASIC[val] or ""
    end
  end
  return table.concat(out)
end

local function decode_ucs2_bytes(bytes, start_idx, byte_len)
  local out = {}
  local i = start_idx
  local limit = math.min(#bytes, start_idx + byte_len - 1)
  while i + 1 <= limit do
    local w1 = bor(lshift(bytes[i], 8), bytes[i + 1])
    if w1 >= 0xD800 and w1 <= 0xDBFF and i + 3 <= limit then
      local w2 = bor(lshift(bytes[i + 2], 8), bytes[i + 3])
      if w2 >= 0xDC00 and w2 <= 0xDFFF then
        local cp = 0x10000 + bor(lshift(w1 - 0xD800, 10), (w2 - 0xDC00))
        out[#out + 1] = cp_to_utf8(cp)
        i = i + 4
      else
        out[#out + 1] = cp_to_utf8(w1)
        i = i + 2
      end
    else
      out[#out + 1] = cp_to_utf8(w1)
      i = i + 2
    end
  end
  return table.concat(out)
end

local function encode_ucs2_bytes(chars)
  local out = {}
  for _, item in ipairs(chars) do
    local cp = item.cp
    if cp <= 0xFFFF then
      out[#out + 1] = band(rshift(cp, 8), 0xFF)
      out[#out + 1] = band(cp, 0xFF)
    else
      local v = cp - 0x10000
      local hi = 0xD800 + rshift(v, 10)
      local lo = 0xDC00 + band(v, 0x3FF)
      out[#out + 1] = band(rshift(hi, 8), 0xFF)
      out[#out + 1] = band(hi, 0xFF)
      out[#out + 1] = band(rshift(lo, 8), 0xFF)
      out[#out + 1] = band(lo, 0xFF)
    end
  end
  return out
end

local function encode_bcd_number(number)
  local clean = number:gsub("[%s%-().]", "")
  local ton_npi = 0x81
  if clean:sub(1, 1) == "+" then
    ton_npi = 0x91
    clean = clean:sub(2)
  elseif #clean >= 11 and clean:sub(1, 2) == "91" then
    -- accept plain digits as national/international cleanly
    ton_npi = 0x81
  end
  local digits = clean:gsub("[^0-9%*#]", "")
  local n_digits = #digits
  if n_digits % 2 == 1 then digits = digits .. "F" end
  local bcd = { n_digits, ton_npi }
  local hexmap = { ["0"]=0,["1"]=1,["2"]=2,["3"]=3,["4"]=4,["5"]=5,["6"]=6,["7"]=7,["8"]=8,["9"]=9,["*"]=10,["#"]=11,["F"]=15 }
  for i = 1, #digits, 2 do
    local d1 = hexmap[digits:sub(i, i)] or 15
    local d2 = hexmap[digits:sub(i + 1, i + 1)] or 15
    bcd[#bcd + 1] = bor(lshift(d2, 4), d1)
  end
  return bcd
end

local function decode_semi_bcd(bytes, start_idx, n_digits)
  local nibmap = { [0]="0",[1]="1",[2]="2",[3]="3",[4]="4",[5]="5",[6]="6",[7]="7",[8]="8",[9]="9",[10]="*",[11]="#",[12]="a",[13]="b",[14]="c" }
  local n_bytes = math.ceil(n_digits / 2)
  local out = {}
  for i = 0, n_bytes - 1 do
    local b = bytes[start_idx + i] or 0xFF
    local lo = band(b, 0x0F)
    local hi = band(rshift(b, 4), 0x0F)
    if lo ~= 15 and #out < n_digits then out[#out + 1] = nibmap[lo] or "" end
    if hi ~= 15 and #out < n_digits then out[#out + 1] = nibmap[hi] or "" end
  end
  return table.concat(out), n_bytes
end

local function decode_scts(bytes, idx)
  local function bcd_byte(b)
    local d1 = band(b, 0x0F)
    local d2 = band(rshift(b, 4), 0x0F)
    return d1 * 10 + d2
  end
  local yr = 2000 + bcd_byte(bytes[idx] or 0)
  local mo = bcd_byte(bytes[idx + 1] or 1)
  local dy = bcd_byte(bytes[idx + 2] or 1)
  local hr = bcd_byte(bytes[idx + 3] or 0)
  local mn = bcd_byte(bytes[idx + 4] or 0)
  local sc = bcd_byte(bytes[idx + 5] or 0)
  local tz_b = bytes[idx + 6] or 0
  local tz_sign = (band(tz_b, 0x08) ~= 0) and -1 or 1
  local tz_q = band(tz_b, 0x07) * 10 + band(rshift(tz_b, 4), 0x0F)
  local tz_mins = tz_sign * tz_q * 15
  local iso = string.format("%04d-%02d-%02dT%02d:%02d:%02d%+03d:%02d",
    yr, mo, dy, hr, mn, sc, tz_sign * math.floor(tz_q / 4), (tz_q % 4) * 15)
  -- Convert SMSC local wall time to UTC epoch, then match host clock so Inbox always sorts newest-first
  local wall_as_utc = os.time({ year = yr, month = mo, day = dy, hour = hr, min = mn, sec = sc })
  local now = os.time()
  local epoch = now
  if wall_as_utc then
    local now_utc_t = os.date("!*t", now)
    local host_tz_sec = os.difftime(now, os.time(now_utc_t))
    epoch = wall_as_utc - (tz_mins * 60) + host_tz_sec
    if math.abs(epoch - now) > 86400 * 30 then
      epoch = now
    end
  end
  return iso, epoch
end

local function decode_addr(bytes, idx)
  local addr_len = bytes[idx] or 0
  local ton_npi = bytes[idx + 1] or 0x81
  local ton = band(rshift(ton_npi, 4), 0x07)
  local n_bytes = math.ceil(addr_len / 2)
  local raw
  if ton == 5 then
    -- Alphanumeric sender ID: addr_len is semi-octets (nibbles)
    local septets = math.floor((addr_len * 4) / 7)
    raw = unpack_gsm7_bytes(bytes, idx + 2, septets, 0)
  else
    raw = decode_semi_bcd(bytes, idx + 2, addr_len)
    if ton == 1 and raw ~= "" then raw = "+" .. raw end
  end
  return raw, idx + 2 + n_bytes
end

-- Encode one or more SMS-SUBMIT PDUs (handles GSM-7, UCS-2, and UDH multipart)
function M.encode_submit(recipient, text, ref_id, request_status)
  local da = encode_bcd_number(recipient)
  local septets = to_gsm7_septets(text)
  local is_gsm7 = (septets ~= nil)
  local ref = band(ref_id or math.random(1, 255), 0xFF)
  local srr_bit = (request_status ~= false) and 0x20 or 0x00
  local pdus = {}

  if is_gsm7 then
    local parts = {}
    if #septets <= 160 then
      parts[1] = septets
    else
      local i = 1
      while i <= #septets do
        local j = math.min(#septets, i + 152)
        -- Avoid splitting an escape sequence (0x1B) at segment boundary
        if j < #septets and septets[j] == 27 then j = j - 1 end
        local seg = {}
        for k = i, j do seg[#seg + 1] = septets[k] end
        parts[#parts + 1] = seg
        i = j + 1
      end
    end
    local total = #parts
    for seq, seg in ipairs(parts) do
      local tpdu = {}
      local udhi = (total > 1) and 0x40 or 0x00
      tpdu[#tpdu + 1] = bor(0x11, bor(srr_bit, udhi)) -- MTI=01 (SUBMIT), VPF=10 (rel)
      tpdu[#tpdu + 1] = 0x00 -- MR
      for _, b in ipairs(da) do tpdu[#tpdu + 1] = b end
      tpdu[#tpdu + 1] = 0x00 -- PID
      tpdu[#tpdu + 1] = 0x00 -- DCS (GSM-7)
      tpdu[#tpdu + 1] = 0xA7 -- VP (24h)
      if total == 1 then
        tpdu[#tpdu + 1] = #seg
        local packed = pack_gsm7_septets(seg, 0)
        for _, b in ipairs(packed) do tpdu[#tpdu + 1] = b end
      else
        local udh = { 0x05, 0x00, 0x03, ref, total, seq }
        tpdu[#tpdu + 1] = 7 + #seg -- septet count including 49 bits (48 UDH + 1 fill)
        for _, b in ipairs(udh) do tpdu[#tpdu + 1] = b end
        local packed = pack_gsm7_septets(seg, 1)
        for _, b in ipairs(packed) do tpdu[#tpdu + 1] = b end
      end
      pdus[#pdus + 1] = {
        tpdu_len = #tpdu,
        hex = "00" .. bytes_to_hex(tpdu),
        encoding = "gsm7",
        part = seq,
        total = total
      }
    end
  else
    local chars = utf8_chars(text)
    local all_bytes = encode_ucs2_bytes(chars)
    local chunks = {}
    if #all_bytes <= 140 then
      chunks[1] = all_bytes
    else
      local cur = {}
      for _, item in ipairs(chars) do
        local cb = encode_ucs2_bytes({ item })
        if #cur + #cb > 134 then
          chunks[#chunks + 1] = cur
          cur = {}
        end
        for _, b in ipairs(cb) do cur[#cur + 1] = b end
      end
      if #cur > 0 then chunks[#chunks + 1] = cur end
    end
    local total = #chunks
    for seq, seg in ipairs(chunks) do
      local tpdu = {}
      local udhi = (total > 1) and 0x40 or 0x00
      tpdu[#tpdu + 1] = bor(0x11, bor(srr_bit, udhi))
      tpdu[#tpdu + 1] = 0x00
      for _, b in ipairs(da) do tpdu[#tpdu + 1] = b end
      tpdu[#tpdu + 1] = 0x00
      tpdu[#tpdu + 1] = 0x08 -- DCS UCS-2
      tpdu[#tpdu + 1] = 0xA7
      if total == 1 then
        tpdu[#tpdu + 1] = #seg
        for _, b in ipairs(seg) do tpdu[#tpdu + 1] = b end
      else
        local udh = { 0x05, 0x00, 0x03, ref, total, seq }
        tpdu[#tpdu + 1] = #udh + #seg
        for _, b in ipairs(udh) do tpdu[#tpdu + 1] = b end
        for _, b in ipairs(seg) do tpdu[#tpdu + 1] = b end
      end
      pdus[#pdus + 1] = {
        tpdu_len = #tpdu,
        hex = "00" .. bytes_to_hex(tpdu),
        encoding = "ucs2",
        part = seq,
        total = total
      }
    end
  end
  return pdus
end

function M.decode(hex)
  local bytes = hex_to_bytes(hex)
  if #bytes < 5 then return nil, "PDU too short" end
  local smsc_len = bytes[1]
  local idx = 2 + smsc_len
  if idx > #bytes then return nil, "Truncated after SMSC" end
  local fo = bytes[idx]
  local mti = band(fo, 0x03)

  if mti == 2 then
    -- SMS-STATUS-REPORT
    local mr = bytes[idx + 1] or 0
    local ra, next_i = decode_addr(bytes, idx + 2)
    local scts_iso, scts_epoch = decode_scts(bytes, next_i)
    local _, dt_epoch = decode_scts(bytes, next_i + 7)
    local st = bytes[next_i + 14] or 0
    return {
      kind = "status_report",
      mr = mr,
      recipient = ra,
      scts = scts_iso,
      timestamp = dt_epoch or scts_epoch,
      tp_st = st,
      delivered = (st < 0x20)
    }
  elseif mti ~= 0 then
    return { kind = "other", mti = mti }
  end

  -- SMS-DELIVER (MTI == 0)
  local udhi = (band(fo, 0x40) ~= 0)
  local oa, next_i = decode_addr(bytes, idx + 1)
  local pid = bytes[next_i] or 0
  local dcs = bytes[next_i + 1] or 0
  local scts_iso, scts_epoch = decode_scts(bytes, next_i + 2)
  local udl = bytes[next_i + 9] or 0
  local ud_start = next_i + 10

  local udh_len_bytes = 0
  local concat = nil
  if udhi and ud_start <= #bytes then
    local udhl = bytes[ud_start] or 0
    udh_len_bytes = 1 + udhl
    local p = ud_start + 1
    local end_p = math.min(#bytes, ud_start + udhl)
    while p + 1 <= end_p do
      local iei = bytes[p]
      local iel = bytes[p + 1]
      if iei == 0x00 and iel == 3 and p + 4 <= end_p then
        concat = { ref = bytes[p + 2], total = bytes[p + 3], seq = bytes[p + 4] }
      elseif iei == 0x08 and iel == 4 and p + 5 <= end_p then
        concat = { ref = bytes[p + 2] * 256 + bytes[p + 3], total = bytes[p + 4], seq = bytes[p + 5] }
      end
      p = p + 2 + iel
    end
  end

  local dcs_group = band(rshift(dcs, 2), 0x03)
  if band(dcs, 0xF0) == 0xF0 then
    dcs_group = (band(dcs, 0x04) ~= 0) and 1 or 0
  end

  local text, enc
  if dcs_group == 2 then
    enc = "ucs2"
    local payload_start = ud_start + udh_len_bytes
    local payload_len = math.max(0, udl - udh_len_bytes)
    text = decode_ucs2_bytes(bytes, payload_start, payload_len)
  elseif dcs_group == 1 then
    enc = "8bit"
    local t = {}
    for i = ud_start + udh_len_bytes, math.min(#bytes, ud_start + udl - 1) do
      t[#t + 1] = string.char(bytes[i])
    end
    text = table.concat(t)
  else
    enc = "gsm7"
    text = unpack_gsm7_bytes(bytes, ud_start, udl, udh_len_bytes)
  end

  return {
    kind = "deliver",
    sender = oa,
    pid = pid,
    dcs = dcs,
    encoding = enc,
    scts = scts_iso,
    timestamp = scts_epoch,
    concat = concat,
    text = text
  }
end

return M
