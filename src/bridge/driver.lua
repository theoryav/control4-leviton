-- Copyright (c) 2026-2027 Steven Stogrin and THEORY. MIT licence, see LICENSE in the source repository.
---------------------------------------------------------------------------
-- Minimal JSON encode/decode (pure Lua 5.1). JSON null decodes to JSON.null
-- (a sentinel) so "field present but null" can be told apart from missing.
---------------------------------------------------------------------------
JSON = { null = setmetatable({}, { __tostring = function() return 'null' end }) }

do
  local escapes = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
                    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }

  local function encStr(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
      return escapes[c] or string.format('\\u%04x', c:byte())
    end) .. '"'
  end

  local function isArray(t)
    local n = 0
    for k in pairs(t) do
      if type(k) ~= 'number' or k < 1 or math.floor(k) ~= k then return false end
      n = n + 1
    end
    return n == #t
  end

  local function enc(v)
    local tv = type(v)
    if v == nil or v == JSON.null then return 'null'
    elseif tv == 'boolean' then return tostring(v)
    elseif tv == 'number' then
      if v ~= v or v == math.huge or v == -math.huge then return 'null' end
      if math.floor(v) == v and math.abs(v) < 1e15 then return string.format('%.0f', v) end
      return string.format('%.10g', v)
    elseif tv == 'string' then return encStr(v)
    elseif tv == 'table' then
      local out = {}
      if next(v) ~= nil and isArray(v) then
        for i = 1, #v do out[i] = enc(v[i]) end
        return '[' .. table.concat(out, ',') .. ']'
      end
      for k, val in pairs(v) do out[#out + 1] = encStr(tostring(k)) .. ':' .. enc(val) end
      return '{' .. table.concat(out, ',') .. '}'
    end
    return 'null'
  end
  JSON.encode = enc

  local function utf8(cp)
    if cp < 0x80 then return string.char(cp)
    elseif cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
    else return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64) end
  end

  function JSON.decode(s)
    if type(s) ~= 'string' then return nil end
    local pos = 1
    local function ws() pos = s:find('[^ \t\r\n]', pos) or (#s + 1) end
    local val
    local function err(m) error('JSON: ' .. m .. ' at ' .. pos, 0) end
    local function str()
      pos = pos + 1
      local buf = {}
      while true do
        local c = s:sub(pos, pos)
        if c == '' then err('unterminated string') end
        if c == '"' then pos = pos + 1; break end
        if c == '\\' then
          local e = s:sub(pos + 1, pos + 1)
          local map = { b = '\b', f = '\f', n = '\n', r = '\r', t = '\t' }
          if e == 'u' then
            buf[#buf + 1] = utf8(tonumber(s:sub(pos + 2, pos + 5), 16) or 63)
            pos = pos + 6
          else
            buf[#buf + 1] = map[e] or e
            pos = pos + 2
          end
        else
          local stop = s:find('["\\]', pos) or (#s + 1)
          buf[#buf + 1] = s:sub(pos, stop - 1)
          pos = stop
        end
      end
      return table.concat(buf)
    end
    function val()
      ws()
      local c = s:sub(pos, pos)
      if c == '{' then
        local t = {}
        pos = pos + 1; ws()
        if s:sub(pos, pos) == '}' then pos = pos + 1; return t end
        while true do
          ws()
          if s:sub(pos, pos) ~= '"' then err('expected key') end
          local k = str(); ws()
          if s:sub(pos, pos) ~= ':' then err('expected :') end
          pos = pos + 1
          t[k] = val(); ws()
          local d = s:sub(pos, pos); pos = pos + 1
          if d == '}' then return t end
          if d ~= ',' then err('expected , or }') end
        end
      elseif c == '[' then
        local t = {}
        pos = pos + 1; ws()
        if s:sub(pos, pos) == ']' then pos = pos + 1; return t end
        while true do
          t[#t + 1] = val(); ws()
          local d = s:sub(pos, pos); pos = pos + 1
          if d == ']' then return t end
          if d ~= ',' then err('expected , or ]') end
        end
      elseif c == '"' then return str()
      elseif s:sub(pos, pos + 3) == 'true' then pos = pos + 4; return true
      elseif s:sub(pos, pos + 4) == 'false' then pos = pos + 5; return false
      elseif s:sub(pos, pos + 3) == 'null' then pos = pos + 4; return JSON.null
      else
        local num = s:match('^-?%d+%.?%d*[eE]?[-+]?%d*', pos)
        if not num or num == '' then err('unexpected character') end
        pos = pos + #num
        return tonumber(num)
      end
    end
    local ok, res = pcall(val)
    if ok then return res end
    return nil, res
  end
end

-- Value helpers: treat JSON null like nil
function jv(v) if v == JSON.null then return nil end return v end
function idstr(v)
  v = jv(v)
  if v == nil then return nil end
  if type(v) == 'number' then return string.format('%.0f', v) end
  return tostring(v)
end
---------------------------------------------------------------------------
-- My Leviton Bridge - THEORY
-- Talks to the My Leviton cloud (my.leviton.com) for LWHEM (Gen 1 hub) and
-- LDATA (Gen 2 Data Hub) smart load centers and Decora Smart Wi-Fi devices, and serves any number
-- of child drivers (Leviton Smart Breaker, Outlet, Dimmer and Fan drivers, installed separately).
-- Parts of the My Leviton cloud protocol handling (login, request headers, panel and breaker
-- endpoints, bandwidth refresh, leg voltages) are adapted from ldata-ha,
-- MIT License, Copyright (c) 2026 ldata-ha contributors. See THIRD_PARTY_NOTICES.md.
---------------------------------------------------------------------------
DRIVER_VERSION = '2027.01.01.2'
UPDATE_REPO = 'theoryav/control4-leviton'
require('hub_reporter')
require('theory_updater')
CHILD_C4Z = 'leviton_smart_breaker.c4z'
OUTLET_C4Z = 'leviton_smart_outlet.c4z'
DIMMER_C4Z = 'leviton_smart_dimmer.c4z'
FAN_C4Z = 'leviton_smart_fan.c4z'
CHILD_FILES = { BREAKER = 'leviton_smart_breaker.c4z', OUTLET = OUTLET_C4Z, DIMMER = DIMMER_C4Z, FAN = FAN_C4Z }
API = 'https://my.leviton.com/api'

S = {
  token = nil, userId = nil,
  accountId = nil, residences = {},
  breakers = {},      -- [breakerId] = normalized breaker table
  outlets = {},       -- ['OUT-' .. id] = normalized Decora on/off device
  childTypes = {},    -- [childDeviceId] = 'OUTLET' | 'DIMMER' | 'FAN' (absent = breaker)
  cts = {},           -- panel current clamps (LWHEM)
  panels = {},        -- [panelId] = { id, name, type, connected }
  children = {},      -- [childDeviceId(string)] = breakerId or ''
  pendingAssign = {}, -- [newDeviceId(string)] = breakerId (from Auto Setup)
  online = false,
  needs2fa = false,
  polling = false, pollStarted = 0,
  loggingIn = false,
  pollTimer = nil, retryTimer = nil, fastTimers = {},
  lastCmds = {},
  loginFailures = 0,
}

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------
function dbg(...)
  local on = Properties['Debug Mode'] == 'On'
  local hub = HubReporter and HubReporter.capture
  if on or hub then
    local t = {}
    for i = 1, select('#', ...) do t[#t + 1] = tostring(select(i, ...)) end
    if on then print('[My Leviton Bridge] ' .. table.concat(t, ' ')) end
    if hub then HubReporter.Log('debug', table.concat(t, ' ')) end
  end
end

function log(...)
  local t = {}
  for i = 1, select('#', ...) do t[#t + 1] = tostring(select(i, ...)) end
  print('[My Leviton Bridge] ' .. table.concat(t, ' '))
  if HubReporter then HubReporter.Log('info', table.concat(t, ' ')) end
end

function setProp(name, value)
  value = tostring(value == nil and '' or value)
  if Properties[name] ~= value then C4:UpdateProperty(name, value) end
end

function setStatus(msg)
  setProp('Status', msg)
  dbg('Status:', msg)
end

function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')) end

function num(v)
  v = jv(v)
  if v == nil then return nil end
  return tonumber(v)
end

function round(v, places)
  if v == nil then return nil end
  local m = 10 ^ (places or 0)
  return math.floor(v * m + 0.5) / m
end

function KillTimer(t) if t and t.Cancel then pcall(function() t:Cancel() end) end return nil end

function persistSave()
  PersistData = PersistData or {}
  PersistData.LEV = {
    token = S.token, userId = S.userId, accountId = S.accountId,
    children = S.children, pendingAssign = S.pendingAssign, childTypes = S.childTypes,
  }
end

function recordCommand(src, cmd, params)
  if Properties['Debug Mode'] ~= 'On' then return end
  local p = {}
  for k, v in pairs(params or {}) do
    if k ~= 'DATA' then p[#p + 1] = k .. '=' .. tostring(v) end
  end
  table.insert(S.lastCmds, 1, os.date('%H:%M:%S') .. ' ' .. src .. ' ' .. tostring(cmd) ..
    (#p > 0 and (' {' .. table.concat(p, ', ') .. '}') or ''))
  while #S.lastCmds > 10 do table.remove(S.lastCmds) end
  setProp('Last Commands Received', table.concat(S.lastCmds, ' | '))
end

---------------------------------------------------------------------------
-- HTTP
---------------------------------------------------------------------------
-- cb(code, decodedJson, rawBody, err)
function Http(method, path, body, extraHeaders, cb)
  local url = (path:sub(1, 4) == 'http') and path or (API .. path)
  local headers = {
    ['Content-Type'] = 'application/json',
    ['Accept'] = 'application/json, text/plain, */*',
    ['Origin'] = 'https://myapp.leviton.com',
    ['Referer'] = 'https://myapp.leviton.com/',
    ['cache-control'] = 'no-cache',
  }
  if S.token then headers['authorization'] = S.token end
  for k, v in pairs(extraHeaders or {}) do headers[k] = v end
  local data = body and JSON.encode(body) or ''
  dbg('HTTP', method, url, (body and body.password) and '(credentials)' or data)

  local function done(code, raw, err)
    local decoded = nil
    if raw and raw ~= '' then decoded = JSON.decode(raw) end
    dbg('HTTP', method, path, '->', code, err or '', (raw and not path:find('/Person/login', 1, true)) and raw:sub(1, 300) or '')
    if code == 401 and not path:find('/Person/login', 1, true) then
      -- Token no longer valid; force a fresh login on the next cycle
      log('Auth token rejected (401); will log in again.')
      S.token = nil
      persistSave()
    end
    local ok, e = pcall(cb, code, decoded, raw, err)
    if not ok then log('Callback error:', e) end
  end

  local ok, e = pcall(function()
    C4:url()
      :SetOptions({ fail_on_error = false, timeout = 30, connect_timeout = 10 })
      :OnDone(function(transfer, responses, errCode, errMsg)
        if errCode ~= 0 then
          done(0, nil, errMsg or ('error ' .. tostring(errCode)))
          return
        end
        local r = responses and responses[#responses] or {}
        done(tonumber(r.code) or 0, r.body, nil)
      end)
      :Custom(url, method, data, headers)
  end)
  if not ok then done(0, nil, tostring(e)) end
end

---------------------------------------------------------------------------
-- Login / discovery
---------------------------------------------------------------------------
function Login()
  local email = trim(Properties['Email'])
  local password = Properties['Password'] or ''
  if email == '' or password == '' then
    setStatus('Enter Email and Password')
    setOnline(false)
    return
  end
  if S.loggingIn then return end
  S.retryTimer = KillTimer(S.retryTimer)
  S.loggingIn = true
  local body = { email = email, password = password }
  local code = trim(Properties['2FA Code'])
  if code ~= '' then body.code = code end
  setStatus('Logging in...')
  Http('POST', '/Person/login?include=user', body, nil, function(status, j, raw, err)
    S.loggingIn = false
    if status == 200 and type(j) == 'table' and jv(j.id) then
      S.token = idstr(j.id)
      S.userId = idstr(j.userId)
      S.needs2fa = false
      S.loginFailures = 0
      if code ~= '' then setProp('2FA Code', '') end
      persistSave()
      dbg('Logged in to My Leviton.')
      Discover()
    elseif (status == 401 or status == 406) and raw and raw:find('two%s*factor') or (raw and raw:find('Requirescode')) then
      S.needs2fa = true
      if code ~= '' then
        setStatus('2FA code rejected - request a new code in the Leviton app and enter it in "2FA Code"')
      else
        setStatus('2FA code required - enter the code Leviton sent you in "2FA Code"')
      end
      setOnline(false)
    elseif status == 401 or status == 406 then
      S.loginFailures = S.loginFailures + 1
      setStatus('Login failed - check Email / Password')
      setOnline(false)
      -- Do not hammer the login endpoint with bad credentials
      scheduleRetry(600)
    else
      S.loginFailures = S.loginFailures + 1
      setStatus('Cannot reach My Leviton (' .. (err or ('HTTP ' .. tostring(status))) .. ') - retrying')
      setOnline(false)
      scheduleRetry(math.min(300, 30 * S.loginFailures))
    end
  end)
end

function scheduleRetry(sec)
  S.retryTimer = KillTimer(S.retryTimer)
  S.retryTimer = C4:SetTimer(sec * 1000, function()
    S.retryTimer = nil
    EnsureSession()
  end)
end

function EnsureSession()
  -- A back-off retry is pending (bad password / cloud down): let it fire instead
  if S.retryTimer then return end
  if S.needs2fa and trim(Properties['2FA Code']) == '' then return end
  if not S.token then Login()
  elseif #S.residences == 0 then Discover()
  else Poll() end
end

local function addResidence(id)
  id = idstr(id)
  if not id then return end
  for _, r in ipairs(S.residences) do if r == id then return end end
  table.insert(S.residences, id)
end

function Discover()
  if not S.token or not S.userId then Login() return end
  setStatus('Finding residences...')
  Http('GET', '/Person/' .. S.userId .. '/residentialPermissions', nil, nil, function(status, j)
    if status ~= 200 or type(j) ~= 'table' then
      setStatus('Could not read account (HTTP ' .. tostring(status) .. ')')
      if not S.token then Login() else scheduleRetry(60) end
      return
    end
    for _, p in ipairs(j) do
      if jv(p.residentialAccountId) and not S.accountId then S.accountId = idstr(p.residentialAccountId) end
      addResidence(p.residenceId)
    end
    persistSave()
    if not S.accountId then
      if #S.residences > 0 then Poll() else setStatus('No residences found on this account') end
      return
    end
    Http('GET', '/ResidentialAccounts/' .. S.accountId .. '/residences', nil, nil, function(st2, j2)
      if st2 == 200 and type(j2) == 'table' then
        for _, r in ipairs(j2) do addResidence(r.id) end
      end
      if #S.residences > 0 then Poll() return end
      Http('GET', '/ResidentialAccounts/' .. S.accountId, nil, nil, function(st3, j3)
        if st3 == 200 and type(j3) == 'table' then addResidence(j3.primaryResidenceId) end
        if #S.residences > 0 then Poll() else setStatus('No residences found on this account') end
      end)
    end)
  end)
end

---------------------------------------------------------------------------
-- Polling
---------------------------------------------------------------------------
function isOnState(b)
  local rs = b.remoteState
  return b.state == 'ManualON' and (rs == nil or rs == '' or rs == 'RemoteON')
end

-- Panel positions on leg 1 (A); the rest are leg 2 (B)
LEG1 = {}
for _, p in ipairs({ 1, 2, 5, 6, 9, 10, 13, 14, 17, 18, 21, 22, 25, 26, 29, 30, 33, 34, 37, 38,
                     41, 42, 45, 46, 49, 50, 53, 54, 57, 58, 61, 62, 65, 66 }) do LEG1[p] = true end

function NormalizeBreaker(raw, panel)
  local model = jv(raw.model)
  if model == nil or model == 'NONE-1' or model == 'NONE-2' then return nil end
  local poles = num(raw.poles) or 1
  local p1, p2 = num(raw.power), num(raw.power2)
  local c1, c2 = num(raw.rmsCurrent), num(raw.rmsCurrent2)
  local v1, v2 = num(raw.rmsVoltage), num(raw.rmsVoltage2)
  local power, current, voltage
  if p1 or p2 then power = (p1 or 0) + (p2 or 0) end
  -- Single-pole breakers on leg 2 report in the "2" fields, so sum both legs
  -- (the unused leg reads 0). Two-pole: average current, add leg voltages.
  if c1 or c2 then
    if poles == 2 then current = ((c1 or 0) + (c2 or 0)) / 2 else current = (c1 or 0) + (c2 or 0) end
  end
  if (v1 or 0) + (v2 or 0) > 1 then
    voltage = (v1 or 0) + (v2 or 0)
  else
    -- Breaker has no voltage reading: use the hub's leg voltage(s)
    local leg1 = LEG1[num(raw.position) or 0]
    if poles == 2 then
      if panel.vA and panel.vB then voltage = panel.vA + panel.vB end
    elseif leg1 then voltage = panel.vA
    else voltage = panel.vB end
  end
  local rs = jv(raw.remoteState)
  if rs == '' then rs = 'RemoteON' end
  local b = {
    id = idstr(raw.id),
    name = trim(jv(raw.name) or ''),
    position = num(raw.position),
    poles = poles,
    rating = num(raw.currentRating),
    model = tostring(model),
    state = jv(raw.currentState) or 'Unknown',
    remoteState = rs or 'RemoteON',
    canRemoteOn = jv(raw.canRemoteOn) == true,
    blinkLED = jv(raw.blinkLED) == true,
    power = round(power, 1), current = round(current, 2), voltage = round(voltage, 1),
    energy = round(num(raw.energyConsumption) and ((num(raw.energyConsumption) or 0) + (num(raw.energyConsumption2) or 0)), 3),
    overCurrent = jv(raw.overCurrent) == true,
    operationalState = jv(raw.operationalState) or 'Normal',
    serial = jv(raw.serialNumber) and tostring(jv(raw.serialNumber)) or '',
    panelId = panel.id, panelName = panel.name,
    panelConnected = panel.connected,
  }
  if b.name == '' then b.name = 'Breaker ' .. tostring(b.position or '?') end
  b.on = isOnState(b)
  return b
end

---------------------------------------------------------------------------
-- Decora Smart Wi-Fi on/off devices (outlets, plug-ins, GFCIs, switches)
---------------------------------------------------------------------------
-- model -> { category, description }
DECORA_MODELS = {
  D215O = { 'OUTLET', 'Outdoor Plug-in' }, D215P = { 'OUTLET', 'Plug-in Outlet' }, D215R = { 'OUTLET', 'Outlet' },
  DW15A = { 'OUTLET', 'Plug-in Outlet' }, DW15P = { 'OUTLET', 'Plug-in Outlet' }, DW15R = { 'OUTLET', 'Outlet' },
  D2GF1 = { 'OUTLET', 'GFCI Outlet' }, D2GF2 = { 'OUTLET', 'GFCI Outlet' },
  D215S = { 'OUTLET', 'Switch' }, DW15S = { 'OUTLET', 'Switch' }, DN15S = { 'OUTLET', 'Switch' }, D2SCS = { 'OUTLET', 'Switch' },
  D23LP = { 'DIMMER', 'Plug-in Dimmer' }, D26HD = { 'DIMMER', 'Dimmer' }, D2ELV = { 'DIMMER', 'ELV Dimmer' },
  D2MSD = { 'DIMMER', 'Motion Dimmer' }, DN6HD = { 'DIMMER', 'Dimmer' }, DW1KD = { 'DIMMER', 'Dimmer' },
  DW3HL = { 'DIMMER', 'Plug-in Dimmer' }, DW6HD = { 'DIMMER', 'Dimmer' }, DWVAA = { 'DIMMER', 'Voice Dimmer' },
  D24SF = { 'FAN', 'Fan Speed Control' }, DW4SF = { 'FAN', 'Fan Speed Control' },
}
GFCI_TEXT = { [''] = 'Protected', GFCI_FAULT = 'Fault', MANUAL_TRIP = 'Test' }

function NormalizeOutlet(raw, rid)
  local model = jv(raw.model)
  local id = idstr(raw.id)
  local info = model and DECORA_MODELS[model]
  if not id or not info then return nil end
  local fault = jv(raw.fault)
  local o = {
    key = 'OUT-' .. id, id = id, residenceId = idstr(jv(raw.residenceId)) or rid,
    name = trim(jv(raw.name) or ('Decora ' .. id)), model = model, category = info[1], kind = info[2],
    on = jv(raw.power) == 'ON', connected = jv(raw.connected) ~= false,
    serial = jv(raw.serial) and tostring(jv(raw.serial)) or '',
    brightness = num(raw.brightness) or 0, canDim = jv(raw.canSetLevel) == true,
    minLevel = num(raw.minLevel), maxLevel = num(raw.maxLevel),
    motion = jv(raw.motionMode) ~= nil, occupied = jv(raw.motionOccupied) == true,
    gfci = (model == 'D2GF1' or model == 'D2GF2'),
    fault = fault == nil and '' or tostring(fault),
  }
  return o
end

function SortedOutlets(category)
  local list = {}
  for _, o in pairs(S.outlets) do
    if not category or o.category == category then list[#list + 1] = o end
  end
  table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
  return list
end

function OutletLabel(o)
  return ((o.name .. ' (' .. o.kind .. ' ' .. o.model .. ')'):gsub('%s*,%s*', ' '))
end

function Poll(force)
  if not S.token then EnsureSession() return end
  if #S.residences == 0 then Discover() return end
  if S.polling and (os.time() - S.pollStarted) < 90 and not force then
    dbg('Poll already running; skipped')
    return
  end
  S.polling = true
  S.pollStarted = os.time()
  local pollId = S.pollStarted .. '-' .. math.random(100000)
  S.currentPoll = pollId

  local newBreakers, newPanels, newOutlets, newCts = {}, {}, {}, {}
  local pending = 0
  local hadError = nil
  local authLost = false

  local function finish()
    if S.currentPoll ~= pollId then return end
    S.polling = false
    if authLost or not S.token then
      setOnline(false)
      EnsureSession()
      return
    end
    if hadError and next(newBreakers) == nil and next(newOutlets) == nil then
      setStatus('Poll failed: ' .. hadError)
      setOnline(false)
      return
    end
    S.breakers = newBreakers
    S.panels = newPanels
    S.outlets = newOutlets
    S.cts = newCts
    OnPollComplete(hadError)
  end

  local function req(method, path, body, headers, cb)
    pending = pending + 1
    Http(method, path, body, headers, function(status, j, raw, err)
      if S.currentPoll ~= pollId then return end
      if status == 401 then authLost = true end
      local ok, e = pcall(cb, status, j, raw, err)
      if not ok then hadError = tostring(e); log('Poll handler error:', e) end
      pending = pending - 1
      if pending == 0 then finish() end
    end)
  end

  local function addBreakers(list, panel)
    if type(list) ~= 'table' then return end
    for _, raw in ipairs(list) do
      if type(raw) == 'table' then
        local b = NormalizeBreaker(raw, panel)
        if b and b.id then newBreakers[b.id] = b end
      end
    end
  end

  local liveRefresh = Properties['Refresh Live Power'] ~= 'No'

  for _, rid in ipairs(S.residences) do
    -- Gen 1 hub (LWHEM)
    req('GET', '/Residences/' .. rid .. '/iotWhems', nil, { filter = '{}' }, function(status, j, raw, err)
      if status ~= 200 or type(j) ~= 'table' then
        if status ~= 404 then hadError = err or ('HTTP ' .. tostring(status)) end
        return
      end
      for _, p in ipairs(j) do
        local pid = idstr(p.id)
        if pid and not pid:find('^LDATA%-') then
          local panel = { id = pid, name = trim(jv(p.name) or 'LWHEM'), type = 'LWHEM',
                          vA = num(p.rmsVoltageA) or num(p.rmsVoltage), vB = num(p.rmsVoltageB) or num(p.rmsVoltage2),
                          connected = jv(p.connected) == true }
          newPanels[pid] = panel
          local function fetch()
            req('GET', '/IotWhems/' .. pid .. '/residentialBreakers', nil, { filter = '{}' }, function(s2, j2, r2, e2)
              if s2 == 200 then addBreakers(j2, panel)
              else hadError = e2 or ('HTTP ' .. tostring(s2)) end
            end)
          end
          req('GET', '/IotWhems/' .. pid .. '/iotCts', nil, { filter = '{}' }, function(s3, j3)
            if s3 ~= 200 or type(j3) ~= 'table' then return end
            for _, ct in ipairs(j3) do
              local usage = jv(ct.usageType)
              if type(ct) == 'table' and usage and usage ~= 'NOT_USED' then
                local key = pid .. ':' .. tostring(jv(ct.channel) or jv(ct.id))
                newCts[key] = { usage = tostring(usage), channel = tostring(jv(ct.channel) or ''), panel = panel.name,
                  power = round((num(ct.activePower) or 0) + (num(ct.activePower2) or 0), 0) }
              end
            end
          end)
          if liveRefresh and panel.connected then
            -- Ask the hub to push fresh readings to the cloud, then read them
            req('PATCH', '/IotWhems/' .. pid, { bandwidth = 1 }, nil, function() fetch() end)
          else
            fetch()
          end
        end
      end
    end)
    -- Decora Smart Wi-Fi devices (non-fatal if the account has none)
    req('GET', '/Residences/' .. rid .. '/iotSwitches', nil, { filter = '{"include":["iotButtons"]}' }, function(status, j)
      if status ~= 200 or type(j) ~= 'table' then return end
      for _, raw in ipairs(j) do
        if type(raw) == 'table' then
          local o = NormalizeOutlet(raw, rid)
          if o then newOutlets[o.key] = o end
        end
      end
    end)
    -- Gen 2 Data Hub (LDATA) - breakers come back inline
    req('GET', '/Residences/' .. rid .. '/residentialBreakerPanels', nil,
      { filter = '{"include":["residentialBreakers"]}' }, function(status, j)
      if status ~= 200 or type(j) ~= 'table' then return end
      for _, p in ipairs(j) do
        local pid = idstr(p.id)
        if pid then
          local panel = { id = pid, name = trim(jv(p.name) or 'LDATA'), type = 'LDATA',
                          vA = num(p.rmsVoltage) or num(p.rmsVoltageA), vB = num(p.rmsVoltage2) or num(p.rmsVoltageB),
                          connected = jv(p.connected) == true or (jv(p.model) == 'DAU' and jv(p.status) == 'READY') }
          newPanels[pid] = panel
          addBreakers(jv(p.residentialBreakers), panel)
          if liveRefresh and panel.connected then
            req('PATCH', '/ResidentialBreakerPanels/' .. pid, { bandwidth = 1 }, nil, function() end)
          end
        end
      end
    end)
  end
end

function setOnline(on)
  if S.online == on then return end
  S.online = on
  C4:SetVariable('ONLINE', on and '1' or '0')
  C4:FireEvent(on and 'Cloud Connected' or 'Cloud Disconnected')
  for child in pairs(S.children) do
    C4:SendToDevice(tonumber(child), 'LEV_BRIDGE_STATUS', { ONLINE = on and '1' or '0', STATUS = Properties['Status'] or '' })
  end
end

function Announce(onlyNew)
  local me = tostring(C4:GetDeviceID())
  local seen = {}
  local devs = {}
  for _, file in pairs(CHILD_FILES) do
    devs = {}
    pcall(function() devs = C4:GetDevicesByC4iName(file) or {} end)
    for k, v in pairs(devs) do
      local id = tonumber(k) or tonumber(v)
      if id then seen[id] = true end
    end
  end
  for child in pairs(S.children) do if tonumber(child) then seen[tonumber(child)] = true end end
  if onlyNew then
    for child in pairs(S.children) do seen[tonumber(child) or -1] = nil end
  end
  for id in pairs(seen) do
    pcall(function() C4:SendToDevice(id, 'LEV_HELLO', { BRIDGE = me }) end)
  end
  dbg('Announced to child drivers')
end

function SortedBreakers()
  local list = {}
  for _, b in pairs(S.breakers) do list[#list + 1] = b end
  table.sort(list, function(a, b)
    if a.panelName ~= b.panelName then return (a.panelName or '') < (b.panelName or '') end
    return (a.position or 999) < (b.position or 999)
  end)
  return list
end

function BreakerLabel(b)
  local multiPanel = 0
  for _ in pairs(S.panels) do multiPanel = multiPanel + 1 end
  local label = string.format('%s - %s (%sA%s)', tostring(b.position or '?'), b.name,
    tostring(b.rating or '?'), b.poles == 2 and ' 2P' or '')
  if multiPanel > 1 then label = b.panelName .. ' / ' .. label end
  -- Composer lists are comma separated
  return (label:gsub('%s*,%s*', ' '))
end

function OnPollComplete(partialError)
  local count, total, tripped = 0, 0, 0
  local summary = {}
  for _, b in ipairs(SortedBreakers()) do
    count = count + 1
    total = total + (b.power or 0)
    if not b.on and b.remoteState ~= 'RemoteOFF' then tripped = tripped + 1 end
    summary[#summary + 1] = string.format('%s [%s%s]', BreakerLabel(b), b.on and 'ON' or b.state,
      b.canRemoteOn and '' or ', no remote on')
  end
  local hubs = {}
  for _, p in pairs(S.panels) do
    hubs[#hubs + 1] = p.name .. ' (' .. p.type .. (p.connected and ', online' or ', OFFLINE') ..
      ((p.vA or p.vB) and string.format(', %sV / %sV', tostring(round(p.vA, 1) or '-'), tostring(round(p.vB, 1) or '-')) or '') .. ')'
  end
  table.sort(hubs)
  setProp('Hubs Found', #hubs > 0 and table.concat(hubs, '; ') or 'None')
  setProp('Breakers Found', count > 0 and table.concat(summary, ' | ') or 'None')
  local function summarize(category)
    local t = {}
    for _, o in ipairs(SortedOutlets(category)) do
      local st = o.on and 'ON' or 'OFF'
      if o.on and category ~= 'OUTLET' then st = 'ON ' .. tostring(o.brightness) .. '%' end
      t[#t + 1] = string.format('%s [%s%s]', OutletLabel(o), st, o.connected and '' or ', OFFLINE')
    end
    return t
  end
  local outs, dims, fans = summarize('OUTLET'), summarize('DIMMER'), summarize('FAN')
  setProp('Outlets Found', #outs > 0 and table.concat(outs, ' | ') or 'None')
  setProp('Dimmers Found', #dims > 0 and table.concat(dims, ' | ') or 'None')
  setProp('Fans Found', #fans > 0 and table.concat(fans, ' | ') or 'None')
  -- Panel current clamps: one NUMBER variable per usage type (e.g. CT_GRID_W, CT_SOLAR_W)
  local ctText, byUsage = {}, {}
  for _, ct in pairs(S.cts) do byUsage[ct.usage] = (byUsage[ct.usage] or 0) + (ct.power or 0) end
  S.ctVars = S.ctVars or {}
  for usage, w in pairs(byUsage) do
    local var = 'CT_' .. usage:upper():gsub('[^%w]', '_') .. '_W'
    if not S.ctVars[var] then C4:AddVariable(var, '0', 'NUMBER', true); S.ctVars[var] = true end
    C4:SetVariable(var, tostring(w))
    ctText[#ctText + 1] = usage .. ': ' .. tostring(w) .. ' W'
  end
  table.sort(ctText)
  setProp('Energy Monitors (CTs)', #ctText > 0 and table.concat(ctText, ' | ') or 'None')
  setProp('Last Poll', os.date('%Y-%m-%d %H:%M:%S'))
  C4:SetVariable('TOTAL_POWER', tostring(round(total, 0)))
  C4:SetVariable('BREAKER_COUNT', tostring(count))

  -- Edge-detect trips across all breakers for the bridge-level event
  S.prevOn = S.prevOn or {}
  for id, b in pairs(S.breakers) do
    if S.prevOn[id] == true and not b.on and b.remoteState ~= 'RemoteOFF' then
      C4:SetVariable('LAST_TRIPPED', b.name)
      C4:FireEvent('Any Breaker Tripped')
    end
    S.prevOn[id] = b.on
  end

  local what = count .. ' breakers' .. (#outs > 0 and (', ' .. #outs .. ' outlets/switches') or '') ..
    (#dims > 0 and (', ' .. #dims .. ' dimmers') or '') .. (#fans > 0 and (', ' .. #fans .. ' fans') or '')
  if count == 0 and #outs == 0 and #dims == 0 and #fans == 0 then
    setStatus('Connected - no Leviton devices found')
  elseif partialError then
    setStatus('Connected - ' .. what .. ' (partial update: ' .. partialError .. ')')
  else
    setStatus('Connected - ' .. what)
  end
  setOnline(true)
  PushAllChildren()
end

---------------------------------------------------------------------------
-- Children
---------------------------------------------------------------------------
function BreakerPayload(b)
  return {
    ID = b.id, NAME = b.name, POSITION = tostring(b.position or ''), POLES = tostring(b.poles or 1),
    RATING = tostring(b.rating or ''), MODEL = b.model, STATE = b.state, REMOTE_STATE = b.remoteState,
    ON = b.on and '1' or '0', CAN_REMOTE_ON = b.canRemoteOn and '1' or '0', BLINK = b.blinkLED and '1' or '0',
    POWER = b.power and tostring(b.power) or '', CURRENT = b.current and tostring(b.current) or '',
    VOLTAGE = b.voltage and tostring(b.voltage) or '', ENERGY = b.energy and tostring(b.energy) or '',
    OVERCURRENT = b.overCurrent and '1' or '0', OP_STATE = b.operationalState,
    PANEL = b.panelName or '', PANEL_ONLINE = b.panelConnected and '1' or '0', SERIAL = b.serial,
    LABEL = BreakerLabel(b),
  }
end

function OutletPayload(o)
  return {
    ID = o.key, NAME = o.name, MODEL = o.model, KIND = o.kind, CATEGORY = o.category, ON = o.on and '1' or '0',
    CONNECTED = o.connected and '1' or '0', SERIAL = o.serial, LABEL = OutletLabel(o),
    BRIGHTNESS = tostring(o.brightness or 0), CAN_DIM = o.canDim and '1' or '0',
    MIN_LEVEL = tostring(o.minLevel or ''), MAX_LEVEL = tostring(o.maxLevel or ''),
    MOTION = o.motion and '1' or '0', OCCUPIED = o.occupied and '1' or '0',
    GFCI = o.gfci and '1' or '0', FAULT = o.fault or '', FAULT_TEXT = GFCI_TEXT[o.fault or ''] or tostring(o.fault),
  }
end

function PushChild(child)
  local bid = S.children[child]
  local dev = tonumber(child)
  if not dev then return end
  if bid and bid:find('^OUT%-') then
    local o = S.outlets[bid]
    if o then
      C4:SendToDevice(dev, 'LEV_UPDATE', OutletPayload(o))
    elseif next(S.outlets) ~= nil then
      C4:SendToDevice(dev, 'LEV_MISSING', { ID = bid })
    end
  elseif bid and bid ~= '' then
    local b = S.breakers[bid]
    if b then
      C4:SendToDevice(dev, 'LEV_UPDATE', BreakerPayload(b))
    elseif next(S.breakers) ~= nil then
      C4:SendToDevice(dev, 'LEV_MISSING', { ID = bid })
    end
  end
end

function PushAllChildren()
  for child in pairs(S.children) do PushChild(child) end
end

function SendList(child)
  local labels, ids = {}, {}
  local ctype = S.childTypes[child]
  if ctype then
    for _, o in ipairs(SortedOutlets(ctype)) do
      labels[#labels + 1] = OutletLabel(o)
      ids[#ids + 1] = o.key
    end
  else
    for _, b in ipairs(SortedBreakers()) do
      labels[#labels + 1] = BreakerLabel(b)
      ids[#ids + 1] = b.id
    end
  end
  C4:SendToDevice(tonumber(child), 'LEV_LIST', {
    LABELS = table.concat(labels, '\n'), IDS = table.concat(ids, '\n'),
    ONLINE = S.online and '1' or '0', STATUS = Properties['Status'] or '',
  })
end

function FastRefresh()
  for _, t in ipairs(S.fastTimers) do KillTimer(t) end
  S.fastTimers = {}
  for _, sec in ipairs({ 3, 8, 15, 30 }) do
    table.insert(S.fastTimers, C4:SetTimer(sec * 1000, function() Poll(true) end))
  end
end

function ControlBreaker(child, bid, action)
  local b = S.breakers[bid]
  local function reply(ok, msg)
    if child then C4:SendToDevice(tonumber(child), 'LEV_RESULT', { OK = ok and '1' or '0', MSG = msg or '', ACTION = action }) end
    if not ok then log('Command', action, 'for', bid, 'failed:', msg) end
  end
  if not S.token then reply(false, 'Bridge not logged in') return end
  if not b then reply(false, 'Unknown breaker') return end
  local body
  if action == 'OFF' then body = { remoteTrip = true }
  elseif action == 'ON' then
    -- The child driver decides (Gen 1 / Gen 2 setting); just pass it through
    body = { remoteOn = true }
  elseif action == 'BLINK_ON' then body = { blinkLED = true }
  elseif action == 'BLINK_OFF' then body = { blinkLED = false }
  else reply(false, 'Unknown action') return end
  dbg('Sending', action, 'to breaker', b.name, '(' .. bid .. ')')
  Http('PUT', '/ResidentialBreakers/' .. bid, body,
    { referer = 'https://my.leviton.com/home/residential-breakers/' .. bid .. '/settings' },
    function(status, j, raw, err)
      if status == 200 then
        reply(true, 'OK')
        FastRefresh()
      elseif status == 401 then
        reply(false, 'Session expired - logging in again')
        EnsureSession()
      else
        local msg = err or ('HTTP ' .. tostring(status))
        if type(j) == 'table' and type(j.error) == 'table' and jv(j.error.message) then msg = msg .. ': ' .. tostring(j.error.message) end
        reply(false, msg)
      end
    end)
end

function ControlOutlet(child, key, action, level)
  local o = S.outlets[key]
  local function reply(ok, msg)
    if child then C4:SendToDevice(tonumber(child), 'LEV_RESULT', { OK = ok and '1' or '0', MSG = msg or '', ACTION = action }) end
    if not ok then log('Command', action, 'for', key, 'failed:', msg) end
  end
  if not S.token then reply(false, 'Bridge not logged in') return end
  if not o then reply(false, 'Unknown outlet') return end
  local body
  if action == 'ON' or action == 'OFF' then body = { power = action }
  elseif action == 'LEVEL' then
    local lvl = math.floor(tonumber(level) or 0)
    if lvl <= 0 then body = { power = 'OFF' }; action = 'OFF'
    else body = { power = 'ON', brightness = math.min(100, lvl) } end
  elseif action == 'IDENTIFY' then body = { identify = 10 }
  elseif action == 'SILENCE_BUZZER' then body = { silenceBuzzer = true }
  else reply(false, 'Unknown action') return end
  dbg('Sending', action, JSON.encode(body), 'to', o.name, '(' .. o.id .. ')')
  Http('PUT', '/Residences/' .. o.residenceId .. '/iotSwitches/' .. o.id, body, nil,
    function(status, j, raw, err)
      if status == 200 then
        reply(true, 'OK')
        -- Decora confirms immediately; show it now, then verify with polls
        if body.power then o.on = (body.power == 'ON') end
        if body.brightness then o.brightness = body.brightness end
        if type(j) == 'table' then
          if jv(j.power) then o.on = jv(j.power) == 'ON' end
          if num(j.brightness) then o.brightness = num(j.brightness) end
        end
        for c, k in pairs(S.children) do if k == key then PushChild(c) end end
        FastRefresh()
      elseif status == 401 then
        reply(false, 'Session expired - logging in again')
        EnsureSession()
      else
        local msg = err or ('HTTP ' .. tostring(status))
        if type(j) == 'table' and type(j.error) == 'table' and jv(j.error.message) then msg = msg .. ': ' .. tostring(j.error.message) end
        reply(false, msg)
      end
    end)
end

---------------------------------------------------------------------------
-- Auto Setup: add one Leviton Smart Breaker driver per unlinked breaker
-- (the breaker driver is bundled inside this agent's c4z/ folder)
---------------------------------------------------------------------------
function AutoSetup(kind)
  local outlets = (kind ~= 'BREAKER')
  local noun = ({ BREAKER = 'breaker', OUTLET = 'outlet', DIMMER = 'dimmer', FAN = 'fan' })[kind] or 'device'
  local file = CHILD_FILES[kind]
  local room = tonumber(trim(Properties['Auto Setup Room']):match('%d+') or '')
  if not room then setProp('Auto Setup Result', 'Pick an Auto Setup Room first') return end
  if (outlets and #SortedOutlets(kind) == 0) or (not outlets and next(S.breakers) == nil) then
    setProp('Auto Setup Result', 'No ' .. noun .. 's found yet - log in and wait for a poll') return
  end
  local linked = {}
  for _, bid in pairs(S.children) do linked[bid] = true end
  for _, bid in pairs(S.pendingAssign) do linked[bid] = true end
  local todo = {}
  if outlets then
    for _, o in ipairs(SortedOutlets(kind)) do if not linked[o.key] then todo[#todo + 1] = { id = o.key, name = o.name } end end
  else
    for _, b in ipairs(SortedBreakers()) do if not linked[b.id] then todo[#todo + 1] = { id = b.id, name = b.name .. ' Breaker' } end end
  end
  if #todo == 0 then setProp('Auto Setup Result', 'All ' .. noun .. 's already have a driver') return end
  setProp('Auto Setup Result', 'Adding ' .. #todo .. ' ' .. noun .. ' drivers...')
  local added, failed = 0, 0
  for i, b in ipairs(todo) do
    C4:SetTimer(i * 2500, function()
      local name = b.name:gsub('%s*,%s*', ' ')
      C4:AddDevice(file, room, name, function(deviceId, info)
        local ids = {}
        if tonumber(deviceId) and tonumber(deviceId) > 0 then ids[#ids + 1] = tonumber(deviceId) end
        if type(info) == 'table' then
          for k, v in pairs(info) do
            if tonumber(v) then ids[#ids + 1] = tonumber(v) end
            if type(v) == 'table' then for _, x in pairs(v) do if tonumber(x) then ids[#ids + 1] = tonumber(x) end end end
          end
        end
        if #ids == 0 then
          failed = failed + 1
          log('Auto Setup: could not add driver for', b.name)
        else
          added = added + 1
          for _, id in ipairs(ids) do S.pendingAssign[tostring(id)] = b.id end
          persistSave()
          -- In case the new driver registered before this callback ran
          C4:SetTimer(8000, function()
            for _, id in ipairs(ids) do
              pcall(function()
                C4:SendToDevice(id, 'LEV_HELLO', { BRIDGE = tostring(C4:GetDeviceID()) })
                C4:SendToDevice(id, 'LEV_ASSIGN', { ID = b.id })
              end)
            end
          end)
        end
        setProp('Auto Setup Result', string.format('Added %d of %d%s', added, #todo,
          failed > 0 and (' (' .. failed .. ' failed - is ' .. file .. ' installed?)') or ''))
      end)
    end)
  end
end

function ReceivedFromProxy(binding, cmd, params)
  -- Child drivers may also talk over the autobound "My Leviton Device Links" connection
  if binding == 1 then ExecuteCommand(cmd, params or {}) end
end

function OnBindingChanged(binding, connected)
  if binding == 1 and connected then C4:SetTimer(2000, function() Announce(true) end) end
end

---------------------------------------------------------------------------
-- Control4 entry points
---------------------------------------------------------------------------
function ExecuteCommand(cmd, params)
  params = params or {}
  if cmd == 'LUA_ACTION' then
    local a = params.ACTION
    if a == 'LoginNow' then S.token = nil; S.residences = {}; S.accountId = nil; Login()
    elseif a == 'RefreshNow' then Poll(true)
    elseif a == 'AutoSetup' then AutoSetup('BREAKER')
    elseif a == 'AutoSetupOutlets' then AutoSetup('OUTLET')
    elseif a == 'AutoSetupDimmers' then AutoSetup('DIMMER')
    elseif a == 'AutoSetupFans' then AutoSetup('FAN')
    elseif a == 'PrintBreakers' then
      local text = DevicesReport()
      print(text)
      if HubReporter then HubReporter.Report('My Leviton Devices', text) end
    elseif a == 'LogOut' then
      S.token, S.userId, S.accountId, S.residences = nil, nil, nil, {}
      persistSave()
      setOnline(false)
      setStatus('Logged out')
    end
    return
  end

  recordCommand('Device', cmd, params)
  local child = params.CHILD
  if cmd == 'LEV_REGISTER' then
    if child then
      if params.TYPE and CHILD_FILES[params.TYPE] and params.TYPE ~= 'BREAKER' then S.childTypes[child] = params.TYPE else S.childTypes[child] = nil end
      params.BREAKER_ID = params.BREAKER_ID or params.DEVICE_ID
      local pending = S.pendingAssign[child]
      if (params.BREAKER_ID or '') == '' and pending then
        S.pendingAssign[child] = nil
        params.BREAKER_ID = pending
        C4:SendToDevice(tonumber(child), 'LEV_ASSIGN', { ID = pending })
      end
      S.children[child] = params.BREAKER_ID or ''
      persistSave()
      SendList(child)
      PushChild(child)
      C4:SendToDevice(tonumber(child), 'LEV_BRIDGE_STATUS', { ONLINE = S.online and '1' or '0', STATUS = Properties['Status'] or '' })
      if not S.polling and next(S.breakers) == nil and next(S.outlets) == nil and S.token then Poll() end
    end
  elseif cmd == 'LEV_UNREGISTER' then
    if child then S.children[child] = nil; S.childTypes[child] = nil; persistSave() end
  elseif cmd == 'LEV_GET_LIST' then
    if child then
      if params.TYPE and CHILD_FILES[params.TYPE] and params.TYPE ~= 'BREAKER' then S.childTypes[child] = params.TYPE end
      SendList(child)
    end
  elseif cmd == 'LEV_CONTROL' then
    local id = params.DEVICE_ID or params.BREAKER_ID or ''
    if id:find('^OUT%-') then ControlOutlet(child, id, params.ACTION, params.LEVEL)
    else ControlBreaker(child, id, params.ACTION) end
  elseif cmd == 'LEV_REFRESH' then
    Poll(true)
  elseif cmd == 'Refresh' then
    Poll(true)
  end
end

function OnPropertyChanged(name)
  local v = Properties[name]
  if name == 'Email' or name == 'Password' then
    S.token, S.userId, S.accountId, S.residences = nil, nil, nil, {}
    S.needs2fa = false
    persistSave()
    C4:SetTimer(1500, function() Login() end)
  elseif name == '2FA Code' then
    if trim(v) ~= '' then S.token = nil; Login() end
  elseif name == 'Poll Interval (seconds)' then
    StartPolling()
  elseif name == 'Debug Mode' then
    StartDebugTimer()
  end
end

function StartPolling()
  S.pollTimer = KillTimer(S.pollTimer)
  local sec = tonumber(Properties['Poll Interval (seconds)']) or 30
  if sec < 10 then sec = 10 end
  S.pollTimer = C4:SetTimer(sec * 1000, function()
    local ok, e = pcall(function()
      if S.token then Poll() else EnsureSession() end
    end)
    if not ok then log('Poll timer error:', e) end
  end, true)
end

function OnDriverInit()
  C4:AddVariable('ONLINE', '0', 'BOOL', true)
  C4:AddVariable('TOTAL_POWER', '0', 'NUMBER', true)
  C4:AddVariable('BREAKER_COUNT', '0', 'NUMBER', true)
  C4:AddVariable('LAST_TRIPPED', '', 'STRING', true)
end

-- Debug output slows the controller: Debug Mode always switches itself off after 10 minutes
-- (also after a controller restart that left it On).
function StartDebugTimer()
  S.debugTimer = KillTimer(S.debugTimer)
  if Properties['Debug Mode'] == 'On' then
    S.debugTimer = C4:SetTimer(10 * 60 * 1000, function()
      S.debugTimer = nil
      C4:UpdateProperty('Debug Mode', 'Off')
      setProp('Last Commands Received', '')
    end)
  else
    setProp('Last Commands Received', '')
  end
end

function OnDriverLateInit()
  StartDebugTimer()
  HubSetup()
  local p = (PersistData or {}).LEV or {}
  S.token, S.userId, S.accountId = p.token, p.userId, p.accountId
  S.children = p.children or {}
  S.pendingAssign = p.pendingAssign or {}
  S.childTypes = p.childTypes or {}
  setStatus('Starting...')
  StartPolling()
  -- Agents may not be visible to child drivers' lookups, so announce ourselves
  C4:SetTimer(4000, function() Announce() end)
  -- Pick up breaker drivers added later
  S.announceTimer = C4:SetTimer(60000, function() Announce(true) end, true)
  C4:SetTimer(3000, function() EnsureSession() end)
end

---------------------------------------------------------------------------
-- Driver Hub (read-only reports for Claude) and GitHub updates
---------------------------------------------------------------------------
REPORT_PROPS = { 'Poll Interval (seconds)', 'Refresh Live Power', 'Auto Setup Result', 'Status', 'Hubs Found', 'Breakers Found', 'Outlets Found', 'Dimmers Found', 'Fans Found', 'Energy Monitors (CTs)', 'Last Poll', 'Last Commands Received' }

function PropertyReport(title)
  local lines = { title .. ' ' .. DRIVER_VERSION .. ' (device ' .. tostring(C4:GetDeviceID()) .. ')' }
  for _, n in ipairs(REPORT_PROPS) do
    local v = Properties[n]
    if v ~= nil and v ~= '' then lines[#lines + 1] = n .. ': ' .. tostring(v) end
  end
  return table.concat(lines, '\n')
end

function DevicesReport()
  local lines = {}
  for _, b in ipairs(SortedBreakers()) do
    lines[#lines + 1] = string.format('%-40s id=%s state=%s remote=%s canRemoteOn=%s power=%sW model=%s',
      BreakerLabel(b), tostring(b.id), tostring(b.state), tostring(b.remoteState), tostring(b.canRemoteOn), tostring(b.power), tostring(b.model))
  end
  for _, o in ipairs(SortedOutlets()) do
    lines[#lines + 1] = string.format('%-40s key=%s %s model=%s on=%s level=%s connected=%s', OutletLabel(o), tostring(o.key), tostring(o.category), tostring(o.model), tostring(o.on), tostring(o.brightness), tostring(o.connected))
  end
  for child, bid in pairs(S.children) do lines[#lines + 1] = 'Child device ' .. child .. ' -> ' .. tostring(bid) .. ' (' .. (S.childTypes[child] or 'BREAKER') .. ')' end
  if #lines == 0 then lines[1] = 'No devices yet (Status: ' .. tostring(Properties['Status']) .. ')' end
  return table.concat(lines, '\n')
end

function BridgeState()
  local nb, no, nc = 0, 0, 0
  for _ in pairs(S.breakers) do nb = nb + 1 end
  for _ in pairs(S.outlets) do no = no + 1 end
  for _ in pairs(S.children) do nc = nc + 1 end
  return { online = S.online == true, logged_in = S.token ~= nil, needs_2fa = S.needs2fa == true,
    breakers = nb, decora_devices = no, child_drivers = nc, status = Properties['Status'] }
end

function HubSetup()
  HubReporter.Setup({
    name = 'My Leviton Bridge',
    version = DRIVER_VERSION,
    actions = {
      { id = 'status_report', label = 'Status Report', readonly = true,
        description = 'Connection status, hubs, devices found, energy monitors and last poll (no account details)',
        run = function() return PropertyReport('My Leviton Bridge') end },
      { id = 'devices_report', label = 'Devices Report', readonly = true,
        description = 'Every breaker and Decora device on the account with state, power and model, and which child driver uses it',
        run = function() return DevicesReport() end },
    },
    state = BridgeState,
  })
  TheoryUpdater.Setup({ repo = UPDATE_REPO, version = DRIVER_VERSION, log = function(m) dbg('Updater:', m) end })
end

-- keep the hub's state snapshot fresh while it is listening
local pollCompleteBase = OnPollComplete
function OnPollComplete(...)
  local r = pollCompleteBase(...)
  if HubReporter and HubReporter.capture then HubReporter.PushState() end
  return r
end

function OnDriverDestroyed()
  KillTimer(S.debugTimer)
  KillTimer(S.pollTimer); KillTimer(S.retryTimer); KillTimer(S.announceTimer)
  for _, t in ipairs(S.fastTimers) do KillTimer(t) end
end
