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
-- Leviton Smart Dimmer - THEORY
-- One instance per Leviton Decora Smart Wi-Fi dimmer (incl. plug-in, ELV and
-- motion dimmers). Appears as a dimmable light. All cloud traffic goes through
-- the "My Leviton Bridge" agent.
---------------------------------------------------------------------------
DRIVER_VERSION = '2027.01.01.3'
UPDATE_REPO = 'theoryav/control4-leviton'
require('hub_reporter')
require('theory_updater')
BRIDGE_C4Z = 'my_leviton_bridge.c4z'
OLD_BRIDGE_C4Z = 'theory_my_leviton_bridge.c4z'  -- name used up to bridge 2.3.2
PROXY = 5001
BTN_TOP, BTN_BOTTOM, BTN_TOGGLE = 300, 301, 302
LED_BINDINGS = { BTN_TOP, BTN_BOTTOM, BTN_TOGGLE }

O = {
  bridge = nil, helloBridge = nil,
  deviceId = '',          -- 'OUT-<leviton id>'
  data = nil, on = nil,
  connected = nil, bridgeOnline = false,
  labels = {}, ids = {},
  lastCmds = {}, lastPush = {},
  regTimer = nil,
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
    if on then print('[Leviton Dimmer ' .. tostring(C4:GetDeviceID()) .. '] ' .. table.concat(t, ' ')) end
    if hub then HubReporter.Log('debug', table.concat(t, ' ')) end
  end
end

function setProp(name, value)
  value = tostring(value == nil and '' or value)
  if Properties[name] ~= value then C4:UpdateProperty(name, value) end
end

function KillTimer(t) if t and t.Cancel then pcall(function() t:Cancel() end) end return nil end
function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')) end

function persistSave()
  PersistData = PersistData or {}
  PersistData.LEVD = { deviceId = O.deviceId }
end

function recordCommand(src, cmd, params)
  if Properties['Debug Mode'] ~= 'On' then return end
  local p = {}
  for k, v in pairs(params or {}) do p[#p + 1] = k .. '=' .. tostring(v) end
  table.sort(p)
  table.insert(O.lastCmds, 1, os.date('%H:%M:%S') .. ' ' .. src .. ' ' .. tostring(cmd) ..
    (#p > 0 and (' {' .. table.concat(p, ', ') .. '}') or ''))
  while #O.lastCmds > 10 do table.remove(O.lastCmds) end
  setProp('Last Commands Received', table.concat(O.lastCmds, ' | '))
end

---------------------------------------------------------------------------
-- Bridge link
---------------------------------------------------------------------------
function FindBridge()
  local bound = nil
  pcall(function() bound = C4:GetBoundProviderDevice(C4:GetDeviceID(), 1) end)
  if tonumber(bound) and tonumber(bound) > 0 then return tonumber(bound) end
  if O.helloBridge then return O.helloBridge end
  local found = nil
  local function scan(t)
    for k, v in pairs(t or {}) do
      local cand = tonumber(k) or tonumber(v)
      if cand and cand ~= C4:GetDeviceID() and (not found or cand < found) then found = cand end
    end
  end
  pcall(function() scan(C4:GetDevicesByC4iName(BRIDGE_C4Z)) end)
  if not found then pcall(function() scan(C4:GetProxyDevicesByName('my_leviton_bridge')) end) end
  if not found then pcall(function() scan(C4:GetDevicesByC4iName(OLD_BRIDGE_C4Z)) end) end
  if not found then pcall(function() scan(C4:GetProxyDevicesByName('theory_my_leviton_bridge')) end) end
  return found
end

function ToBridge(cmd, params)
  O.bridge = FindBridge()
  if not O.bridge then
    setProp('Bridge', 'Not found')
    setProp('Status', 'No My Leviton Bridge found - add it under Agents')
    return false
  end
  setProp('Bridge', 'My Leviton Bridge (device ' .. tostring(O.bridge) .. ')')
  params = params or {}
  params.CHILD = tostring(C4:GetDeviceID())
  params.TYPE = 'DIMMER'
  dbg('->bridge', O.bridge, cmd, params.ACTION or '')
  C4:SendToDevice(O.bridge, cmd, params)
  return true
end

function Register()
  ToBridge('LEV_REGISTER', { DEVICE_ID = O.deviceId or '' })
end

---------------------------------------------------------------------------
-- State reporting / LEDs
---------------------------------------------------------------------------
function ColorProp(prop, def)
  local v = Properties[prop] or ''
  local r, g, b = v:match('(%d+)%s*,%s*(%d+)%s*,%s*(%d+)')
  if r then return string.format('%02x%02x%02x', tonumber(r), tonumber(g), tonumber(b)) end
  if v:match('^#?%x%x%x%x%x%x$') then return (v:gsub('#', '')):lower() end
  return def
end

function SendButtonColors(binding)
  C4:SendToProxy(binding, 'BUTTON_COLORS', {
    ON_COLOR = { COLOR_STR = ColorProp('LED On Color', '0000ff') },
    OFF_COLOR = { COLOR_STR = ColorProp('LED Off Color', '000000') },
  }, 'NOTIFY')
end

function UpdateLEDs()
  local st = O.on and '1' or '0'
  for _, b in ipairs(LED_BINDINGS) do C4:SendToProxy(b, 'MATCH_LED_STATE', { STATE = st }) end
end

function CurrentLevel()
  if not O.on then return 0 end
  local b = tonumber(O.level) or 0
  if b <= 0 then b = 100 end
  return b
end

function ReportLevel()
  local lvl = tostring(CurrentLevel())
  C4:SendToProxy(PROXY, 'LIGHT_LEVEL', lvl, 'NOTIFY')
  C4:SendToProxy(PROXY, 'LIGHT_BRIGHTNESS_CHANGED', { LIGHT_BRIGHTNESS_CURRENT = lvl })
  UpdateLEDs()
end

function OnUpdate(d)
  O.data = d
  local on = d.ON == '1'
  local connected = d.CONNECTED == '1'
  local was, wasConn = O.on, O.connected
  local wasLevel = O.level
  O.on, O.connected = on, connected
  O.level = tonumber(d.BRIGHTNESS) or O.level

  setProp('Dimmer ID', d.ID)
  setProp('State', on and ('On ' .. tostring(CurrentLevel()) .. '%') or 'Off')
  setProp('Device Info', string.format('%s | Model %s | S/N %s', d.KIND or '', d.MODEL or '', d.SERIAL or ''))
  setProp('Last Update', os.date('%Y-%m-%d %H:%M:%S'))
  setProp('Status', connected and 'OK' or 'Dimmer offline (not connected to Wi-Fi/cloud)')
  if d.LABEL and d.LABEL ~= '' and Properties['Dimmer'] ~= d.LABEL then setProp('Dimmer', d.LABEL) end

  C4:SetVariable('LIGHT_ON', on and '1' or '0')
  C4:SetVariable('LIGHT_LEVEL', tostring(CurrentLevel()))
  C4:SetVariable('ONLINE', connected and '1' or '0')
  ReportLevel()

  if was ~= nil and was ~= on then C4:FireEvent(on and 'Light On' or 'Light Off') end
  if wasLevel ~= nil and on and was and wasLevel ~= O.level then C4:FireEvent('Level Changed') end
  if d.MOTION == '1' then
    local occ = d.OCCUPIED == '1'
    setProp('Motion', occ and 'Occupied' or 'Vacant')
    C4:SetVariable('MOTION_OCCUPIED', occ and '1' or '0')
    if O.occupied ~= nil and occ ~= O.occupied then C4:FireEvent(occ and 'Motion Detected' or 'Motion Cleared') end
    O.occupied = occ
  else
    setProp('Motion', 'n/a')
  end
  if wasConn == true and not connected then C4:FireEvent('Dimmer Offline') end
  if wasConn == false and connected then C4:FireEvent('Dimmer Online') end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
function Refuse(reason, event)
  setProp('Last Command Result', os.date('%H:%M:%S') .. ' ' .. reason)
  if event then C4:FireEvent(event) end
  ReportLevel()
end

function SendLevel(level)
  -- Debounce slider drags: send only the last level within 400 ms
  O.pendingLevel = level
  if O.levelTimer then return end
  O.levelTimer = C4:SetTimer(400, function()
    O.levelTimer = nil
    local lvl = O.pendingLevel
    O.pendingLevel = nil
    if lvl == nil then return end
    setProp('Last Command Result', os.date('%H:%M:%S') .. ' Sending level ' .. lvl .. '...')
    if not ToBridge('LEV_CONTROL', { DEVICE_ID = O.deviceId, ACTION = 'LEVEL', LEVEL = tostring(lvl) }) then
      Refuse('No bridge', 'Command Failed')
    end
  end)
end

function Do(action)
  if O.deviceId == '' then Refuse('No dimmer selected') return end
  if action == 'TOGGLE' then action = O.on and 'OFF' or 'ON' end
  if action == 'ON' and O.on == true then ReportLevel() return end
  if action == 'OFF' and O.on == false then ReportLevel() return end
  setProp('Last Command Result', os.date('%H:%M:%S') .. ' Sending ' .. action .. '...')
  if not ToBridge('LEV_CONTROL', { DEVICE_ID = O.deviceId, ACTION = action }) then
    Refuse('No bridge', 'Command Failed')
  end
end

function HandleLevel(level)
  level = math.floor(tonumber(level) or 0)
  if O.deviceId == '' then Refuse('No dimmer selected') return end
  if level <= 0 then Do('OFF') return end
  if level > 100 then level = 100 end
  SendLevel(level)
end

function HandleButton(binding, kind)
  if kind ~= 'DO_PUSH' then return end
  local now = (C4.GetTime and C4:GetTime()) or (os.time() * 1000)
  if O.lastPush[binding] and now - O.lastPush[binding] < 400 then return end
  O.lastPush[binding] = now
  if binding == BTN_TOP then Do('ON')
  elseif binding == BTN_BOTTOM then Do('OFF')
  elseif binding == BTN_TOGGLE then Do('TOGGLE') end
end

function HandleButtonAction(p)
  local id, act = tonumber(p.BUTTON_ID), tonumber(p.ACTION)
  local key = 'proxy' .. tostring(id)
  if act == 1 then
    O.lastPush[key] = true
  elseif act == 2 or act == 0 then
    if O.lastPush[key] then O.lastPush[key] = nil return end
  else
    return
  end
  if id == 0 then Do('ON') elseif id == 1 then Do('OFF') elseif id == 2 then Do('TOGGLE') end
  C4:SendToProxy(PROXY, 'BUTTON_ACTION', p, 'NOTIFY')
end

function ReceivedFromProxy(binding, cmd, params)
  params = params or {}
  if binding == 1 then ExecuteCommand(cmd, params) return end
  recordCommand('Proxy' .. tostring(binding), cmd, params)
  if binding == PROXY then
    if cmd == 'ON' or cmd == 'DYNAMIC_ON' then Do('ON')
    elseif cmd == 'OFF' or cmd == 'DYNAMIC_OFF' then Do('OFF')
    elseif cmd == 'TOGGLE' then Do('TOGGLE')
    elseif cmd == 'SET_LEVEL' or cmd == 'RAMP_TO_LEVEL' then HandleLevel(params.LEVEL)
    elseif cmd == 'SET_BRIGHTNESS_TARGET' then HandleLevel(params.LIGHT_BRIGHTNESS_TARGET)
    elseif cmd == 'BUTTON_ACTION' then HandleButtonAction(params)
    elseif cmd == 'GET_LIGHT_LEVEL' or cmd == 'GET_CONNECTED_STATE' then ReportLevel()
    end
  elseif binding == BTN_TOP or binding == BTN_BOTTOM or binding == BTN_TOGGLE then
    if cmd == 'DO_PUSH' or cmd == 'DO_CLICK' or cmd == 'DO_RELEASE' then HandleButton(binding, cmd)
    elseif cmd == 'REQUEST_BUTTON_COLORS' then SendButtonColors(binding); UpdateLEDs() end
  end
end

function OnBindingChanged(binding, connected)
  if binding == 1 and connected then C4:SetTimer(1000, function() Register() end) return end
  if connected and (binding == BTN_TOP or binding == BTN_BOTTOM or binding == BTN_TOGGLE) then
    C4:SetTimer(500, function() SendButtonColors(binding); UpdateLEDs() end)
  end
end

---------------------------------------------------------------------------
-- Messages from the bridge
---------------------------------------------------------------------------
function ApplyList(labels, ids)
  O.labels, O.ids = {}, {}
  for l in (labels or ''):gmatch('[^\n]+') do O.labels[#O.labels + 1] = l end
  for i in (ids or ''):gmatch('[^\n]+') do O.ids[#O.ids + 1] = i end
  C4:UpdatePropertyList('Dimmer', table.concat(O.labels, ','))
  for i, id in ipairs(O.ids) do
    if id == O.deviceId and Properties['Dimmer'] ~= O.labels[i] then setProp('Dimmer', O.labels[i]) end
  end
end

function Assign(id)
  if id and id ~= '' and id ~= O.deviceId then
    O.deviceId = id
    O.on, O.data, O.connected, O.level, O.occupied = nil, nil, nil, nil, nil
    persistSave()
    setProp('Dimmer ID', id)
    Register()
  end
end

function ExecuteCommand(cmd, params)
  params = params or {}
  if cmd == 'LUA_ACTION' then
    local a = params.ACTION
    recordCommand('Action', a, {})
    if a == 'Turn On' then Do('ON')
    elseif a == 'Turn Off' then Do('OFF')
    elseif a == 'Toggle' then Do('TOGGLE')
    elseif a == 'Set Level' then HandleLevel(params.LEVEL)
    elseif a == 'Identify (flash LED)' then ToBridge('LEV_CONTROL', { DEVICE_ID = O.deviceId, ACTION = 'IDENTIFY' })
    elseif a == 'Refresh Dimmer List' then ToBridge('LEV_GET_LIST', {}); ToBridge('LEV_REFRESH', {})
    end
    return
  end
  recordCommand('Device', cmd, params)

  if cmd == 'LEV_HELLO' then
    local id = tonumber(params.BRIDGE or '')
    if id then O.helloBridge = id; Register() end
  elseif cmd == 'LEV_ASSIGN' then
    Assign(params.ID)
  elseif cmd == 'LEV_UPDATE' then
    if params.ID == O.deviceId then OnUpdate(params) end
  elseif cmd == 'LEV_LIST' then
    ApplyList(params.LABELS, params.IDS)
  elseif cmd == 'LEV_MISSING' then
    setProp('Status', 'Selected dimmer not found on the My Leviton account')
  elseif cmd == 'LEV_RESULT' then
    local ok = params.OK == '1'
    setProp('Last Command Result', os.date('%H:%M:%S') .. ' ' .. tostring(params.ACTION) .. ': ' .. (ok and 'sent' or ('FAILED - ' .. tostring(params.MSG))))
    if not ok then C4:FireEvent('Command Failed'); ReportLevel() end
  elseif cmd == 'LEV_BRIDGE_STATUS' then
    local online = params.ONLINE == '1'
    if O.bridgeOnline and not online then C4:FireEvent('Communication Lost') end
    O.bridgeOnline = online
    if not online then setProp('Status', 'Bridge offline: ' .. tostring(params.STATUS)) end
  elseif cmd == 'On' then Do('ON')
  elseif cmd == 'Off' then Do('OFF')
  elseif cmd == 'Toggle' then Do('TOGGLE')
  elseif cmd == 'Set Level' then HandleLevel(params.LEVEL or params.Level)
  end
end

---------------------------------------------------------------------------
-- Properties / lifecycle
---------------------------------------------------------------------------
function OnPropertyChanged(name)
  local v = Properties[name]
  if name == 'Debug Mode' then StartDebugTimer() return end
  if name == 'Dimmer' then
    for i, l in ipairs(O.labels) do
      if l == v then Assign(O.ids[i]) return end
    end
  elseif name == 'LED On Color' or name == 'LED Off Color' then
    for _, b in ipairs(LED_BINDINGS) do SendButtonColors(b) end
    UpdateLEDs()
  end
end

function OnDriverInit()
  C4:AddVariable('LIGHT_ON', '0', 'BOOL', true)
  C4:AddVariable('LIGHT_LEVEL', '0', 'NUMBER', true)
  C4:AddVariable('MOTION_OCCUPIED', '0', 'BOOL', true)
  C4:AddVariable('ONLINE', '0', 'BOOL', true)
end

-- Debug output slows the controller: Debug Mode always switches itself off after 10 minutes
-- (also after a controller restart that left it On).
function StartDebugTimer()
  O.debugTimer = KillTimer(O.debugTimer)
  if Properties['Debug Mode'] == 'On' then
    O.debugTimer = C4:SetTimer(10 * 60 * 1000, function()
      O.debugTimer = nil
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
  local p = (PersistData or {}).LEVD or {}
  O.deviceId = p.deviceId or ''
  setProp('Dimmer ID', O.deviceId)
  setProp('Status', 'Connecting to bridge...')
  C4:SetTimer(5000, function() Register() end)
  O.regTimer = C4:SetTimer(5 * 60 * 1000, function() Register() end, true)
end

---------------------------------------------------------------------------
-- Driver Hub (read-only reports for Claude) and GitHub updates
---------------------------------------------------------------------------
REPORT_PROPS = { 'Bridge', 'Dimmer', 'Dimmer ID', 'Status', 'State', 'Motion', 'Device Info', 'Last Update', 'Last Command Result', 'Last Commands Received' }

function PropertyReport(title)
  local lines = { title .. ' ' .. DRIVER_VERSION .. ' (device ' .. tostring(C4:GetDeviceID()) .. ')' }
  for _, n in ipairs(REPORT_PROPS) do
    local v = Properties[n]
    if v ~= nil and v ~= '' then lines[#lines + 1] = n .. ': ' .. tostring(v) end
  end
  return table.concat(lines, '\n')
end

function HubSetup()
  HubReporter.Setup({
    name = 'Leviton Smart Dimmer',
    version = DRIVER_VERSION,
    actions = {
      { id = 'device_report', label = 'Device Report', readonly = true,
        description = 'Status, state, linked bridge, device info and last command result',
        run = function() return PropertyReport('Leviton Smart Dimmer') end },
    },
    state = function()
      return { status = Properties['Status'], state = Properties['State'], bridge = Properties['Bridge'] }
    end,
  })
  TheoryUpdater.Setup({ repo = UPDATE_REPO, version = DRIVER_VERSION, log = function(m) dbg('Updater:', m) end })
end

-- keep the hub's state snapshot fresh while it is listening
local onUpdateBase = OnUpdate
function OnUpdate(...)
  local r = onUpdateBase(...)
  if HubReporter and HubReporter.capture then HubReporter.PushState() end
  return r
end

function OnDriverDestroyed()
  KillTimer(O.debugTimer)
  KillTimer(O.regTimer)
  if O.bridge then C4:SendToDevice(O.bridge, 'LEV_UNREGISTER', { CHILD = tostring(C4:GetDeviceID()) }) end
end
